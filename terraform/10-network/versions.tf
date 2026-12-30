terraform {
  required_version = ">= 1.10"

  # bucket/region은 ../backend.hcl, key는 Makefile에서 주입 (partial configuration)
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
      # 실행 폴더에 따라 바뀌지 않게 문자열로 고정 (TS-008: -chdir로 plan하면 모든 태그가 바뀌고 노드 교체가 잡혔다)
      Layer = "10-network"
    }
  }
}
