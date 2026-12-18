terraform {
  required_version = ">= 1.10"

  # bootstrap은 state 버킷 자체를 만들기 때문에 local state 사용 (terraform.tfstate는 gitignore)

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
