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
      Layer     = basename(path.cwd)
    }
  }
}
