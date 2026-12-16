#!/usr/bin/env bash
# Verify the EKS test-bed. Run at the start of every experimental session.
set -uo pipefail
kubectl cluster-info >/dev/null 2>&1 || {
  echo "Can't reach the cluster. Run: aws eks update-kubeconfig --region eu-central-1 --name incident-agent"
  exit 1
}

PASS=0; FAIL=0
check() {
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then printf '  [ OK ] %s\n' "$label"; PASS=$((PASS+1))
  else printf '  [FAIL] %s\n' "$label"; FAIL=$((FAIL+1)); fi
}

# True if every pod in namespace $1 (optionally filtered by label selector $3)
# runs on a node labelled workload-tier=$2. Checks labels, not node names,
# so it works however the nodes are named.
pods_on_tier() {
  local ns="$1" tier="$2" selector="${3:-}"
  local tier_nodes pod_nodes
  tier_nodes=" $(kubectl get nodes -l "workload-tier=$tier" -o jsonpath='{.items[*].metadata.name}') "
  pod_nodes=$(kubectl get pods -n "$ns" ${selector:+-l "$selector"} -o jsonpath='{.items[*].spec.nodeName}')
  [ -n "$pod_nodes" ] || return 1
  for n in $pod_nodes; do
    [[ "$tier_nodes" == *" $n "* ]] || return 1
  done
}

# True if the system node has spare pod capacity (EKS limits pods per instance).
system_node_has_room() {
  local node used max
  node=$(kubectl get nodes -l workload-tier=system -o jsonpath='{.items[0].metadata.name}')
  used=$(kubectl get pods -A --field-selector "spec.nodeName=$node" --no-headers | wc -l)
  max=$(kubectl get node "$node" -o jsonpath='{.status.allocatable.pods}')
  [ "$used" -lt "$max" ]
}

# Small test helpers. Each returns 0 (pass) or non-zero (fail) for check().
# Functions instead of bash -c '...' strings, so shellcheck can check them.
ready_nodes_is() {
  [ "$(kubectl get nodes --no-headers | grep -c " Ready ")" -eq "$1" ]
}
tier_nodes_is() {
  local tier="$1" want="$2"
  [ "$(kubectl get nodes -l "workload-tier=$tier" --no-headers | wc -l)" -eq "$want" ]
}
running_pods_at_least() {
  local ns="$1" selector="$2" want="$3"
  [ "$(kubectl get pods -n "$ns" -l "$selector" --no-headers | grep -c Running)" -ge "$want" ]
}
chaos_daemons_ready_is() {
  [ "$(kubectl get ds chaos-daemon -n chaos-mesh -o jsonpath='{.status.numberReady}')" -eq "$1" ]
}

echo "=== Cluster ==="
check "API server reachable"             kubectl cluster-info
check "4 nodes Ready"                    ready_nodes_is 4
check "2 application nodes"              tier_nodes_is application 2
check "1 observability node"             tier_nodes_is observability 1
check "1 system node"                    tier_nodes_is system 1
check "nodes in the VPC (10.0.x)"        bash -c '! kubectl get nodes -o jsonpath="{.items[*].status.addresses[?(@.type==\"InternalIP\")].address}" | tr " " "\n" | grep -qv "^10\.0\."'
check "system node has pod capacity"     system_node_has_room

echo "=== Application ==="
check "all boutique deployments up"      bash -c 'kubectl get deploy -n boutique -o json | python3 -c "
import json,sys
d=json.load(sys.stdin)[\"items\"]
sys.exit(0 if d and all(i[\"status\"].get(\"availableReplicas\",0)>0 for i in d) else 1)"'
check "boutique pods on application tier" pods_on_tier boutique application

echo "=== Observability ==="
check "prometheus pod running"           running_pods_at_least observability app.kubernetes.io/name=prometheus 1
check "grafana pod running"              running_pods_at_least observability app.kubernetes.io/name=grafana 1
check "loki pod running"                 running_pods_at_least observability app=loki 1
check "prometheus on observability tier" pods_on_tier observability observability app.kubernetes.io/name=prometheus

echo "=== Chaos tooling ==="
check "chaos-mesh controller running"    running_pods_at_least chaos-mesh app.kubernetes.io/component=controller-manager 1
check "chaos-daemon on every node"       chaos_daemons_ready_is 4
check "chaos controllers on system tier" pods_on_tier chaos-mesh system app.kubernetes.io/component=controller-manager
check "PodChaos CRD registered"          kubectl get crd podchaos.chaos-mesh.org
check "NetworkChaos CRD registered"      kubectl get crd networkchaos.chaos-mesh.org

echo
echo "Passed: $PASS   Failed: $FAIL"
[ "$FAIL" -eq 0 ] || { echo "Environment NOT ready."; exit 1; }
echo "Environment verified."