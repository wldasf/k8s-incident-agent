resource "random_id" "suffix" {
  byte_length = 4
}

#trivy:ignore:AVD-AWS-0132 S3 default SSE-S3 encryption is enough; no secrets stored here
resource "aws_s3_bucket" "tfstate" {
  bucket = "k8s-incident-agent-tfstate-${random_id.suffix.hex}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AVD-AWS-0132 S3 default SSE-S3 encryption is enough; no secrets stored here
resource "aws_s3_bucket" "results" {
  bucket = "k8s-incident-agent-results-${random_id.suffix.hex}"
}

resource "aws_s3_bucket_public_access_block" "results" {
  bucket = aws_s3_bucket.results.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}