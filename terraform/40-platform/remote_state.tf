data "aws_caller_identity" "current" {}

# vpc_id → LBC vpcId (annotation aws_vpc_id)
data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "awsproject-tfstate-${data.aws_caller_identity.current.account_id}"
    key    = "10-network/terraform.tfstate"
    region = var.region
  }
}

# 클러스터 접속 정보 → helm/kubernetes provider
data "terraform_remote_state" "eks" {
  backend = "s3"
  config = {
    bucket = "awsproject-tfstate-${data.aws_caller_identity.current.account_id}"
    key    = "20-eks/terraform.tfstate"
    region = var.region
  }
}

# 데이터 엔드포인트 → 앱 Helm values (annotation)
data "terraform_remote_state" "data" {
  backend = "s3"
  config = {
    bucket = "awsproject-tfstate-${data.aws_caller_identity.current.account_id}"
    key    = "30-data/terraform.tfstate"
    region = var.region
  }
}
