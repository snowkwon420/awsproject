# 상시 유지 레이어 (make down 대상이 아님)
# - state_bucket.tf : 다른 레이어의 tfstate를 담는 S3 버킷
# - ecr.tf          : 앱 이미지 저장소 5개 + lifecycle
# - github_oidc.tf  : GitHub Actions가 키 없이 ECR에 push하기 위한 OIDC 공급자와 역할

# 버킷 이름에 계정 ID를 넣어 전역에서 유일하게 만든다 (코드에는 계정 ID를 적지 않는다)
data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # backend.hcl.example, 각 레이어 remote_state.tf의 이름과 같아야 한다
  state_bucket_name = "awsproject-tfstate-${local.account_id}"

  # upstream 이미지 이름을 따른다 (cart 단수, 계약 §3)
  ecr_services = ["ui", "catalog", "cart", "orders", "checkout"]
}
