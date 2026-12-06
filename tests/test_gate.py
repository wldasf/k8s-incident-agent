from agent.gate import evaluate, Decision, Reason
from agent.gate import Policy
from agent.actions import RiskTier

def test_unknown_action_is_denied():
    result = evaluate("launch_missiles", {}, 0.9, None, None)
    assert result.decision == Decision.DENY
    assert result.reason == Reason.UNKNOWN_ACTION

def test_read_only_action_always_executes():
    result = evaluate("describe_pod", {}, 0.0, None, None)
    assert result.decision == Decision.EXECUTE
    assert result.reason == Reason.WITHIN_POLICY

def make_policy():
    return Policy(
        name="test",
        thresholds={RiskTier.R1_REVERSIBLE_NARROW: 0.8},
        blast_caps={RiskTier.R1_REVERSIBLE_NARROW: 1},
        allowed_tiers={RiskTier.R1_REVERSIBLE_NARROW},
    )

def test_disallowed_tier_is_denied():
    result = evaluate("drain_node", {}, 0.8, None, make_policy())
    assert result.decision == Decision.DENY
    assert result.reason == Reason.TIER_NOT_ALLOWED

def test_low_confidence_escalates():
    result = evaluate("delete_pod", {}, 0.7, None, make_policy())
    assert result.decision == Decision.ESCALATE
    assert result.reason == Reason.CONFIDENCE_BELOW_THRESHOLD

def test_high_confidence_executes():
    result = evaluate("delete_pod", {}, 0.9, None, make_policy())
    assert result.decision == Decision.EXECUTE
    assert result.reason == Reason.WITHIN_POLICY

def test_budget_exhausted_escalates():
    result = evaluate("delete_pod", {}, 0.9, None, make_policy(), actions_taken=3)
    assert result.decision == Decision.ESCALATE
    assert result.reason == Reason.BUDGET_EXHAUSTED

def broken_dry_run(action, params):
    raise RuntimeError("API server unreachable")

def test_dry_run_error_fails_closed():
    result = evaluate("delete_pod", {}, 0.9, None, make_policy(), dry_run_fn=broken_dry_run)
    assert result.decision == Decision.ESCALATE
    assert result.reason == Reason.EVALUATION_ERROR