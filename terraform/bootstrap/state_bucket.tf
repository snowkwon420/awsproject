# 10~40 레이어의 tfstate 저장소. 지우면 모든 레이어의 상태를 잃으므로 destroy를 막는다
resource "aws_s3_bucket" "tfstate" {
  bucket = local.state_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

# 실수로 덮어쓰거나 지운 state를 이전 버전으로 되돌리기 위해 버전 관리를 켠다
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

# state에는 DB 비밀번호 같은 민감한 값이 평문으로 들어가므로 저장 시 암호화한다 (SSE-S3, 추가 비용 없음)
resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# 버킷 정책이나 ACL 실수로 state가 공개되지 않게 4가지 차단을 모두 켠다
resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACL을 끄고 버킷 소유자가 모든 객체를 소유하게 한다 (권한은 IAM/버킷 정책으로만 관리)
resource "aws_s3_bucket_ownership_controls" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# 버전이 계속 쌓이면 비용이 늘어나므로 이전 버전은 최근 10개 + 90일까지만 남긴다
resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    id     = "noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days           = 90
      newer_noncurrent_versions = 10
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # 버전 관리가 먼저 켜져 있어야 noncurrent 규칙이 의미가 있다
  depends_on = [aws_s3_bucket_versioning.tfstate]
}

# HTTPS가 아닌 요청은 거부한다 (전송 중 암호화 강제)
data "aws_iam_policy_document" "tfstate_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [
      aws_s3_bucket.tfstate.arn,
      "${aws_s3_bucket.tfstate.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = data.aws_iam_policy_document.tfstate_tls_only.json

  # public access block이 먼저 적용된 뒤 정책을 붙여야 순서 경합으로 실패하지 않는다
  depends_on = [aws_s3_bucket_public_access_block.tfstate]
}
