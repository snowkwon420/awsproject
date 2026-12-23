terraform {
  required_version = ">= 1.10"

  # 자기가 만든 state 버킷에 자기 state를 둔다 (key=bootstrap/terraform.tfstate, Makefile에서 주입)
  # 새 계정에서 처음 만들 때만: 이 블록을 주석 처리 → apply(local state) → 다시 살리고
  #   terraform init -migrate-state -backend-config=../backend.hcl -backend-config="key=bootstrap/terraform.tfstate"
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Layer     = "bootstrap"
    }
  }
}
