data "aws_caller_identity" "current" {}

data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "awsproject-tfstate-${data.aws_caller_identity.current.account_id}"
    key    = "10-network/terraform.tfstate"
    region = var.region
  }
}

