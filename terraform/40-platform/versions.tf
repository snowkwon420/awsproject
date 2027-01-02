terraform {
  required_version = ">= 1.10"

  # bucket/region은 ../backend.hcl, key는 Makefile에서 주입 (partial configuration)
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # ArgoCD와 루트 Application을 Helm 릴리스로 설치
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    # argocd 네임스페이스와 GitOps Bridge cluster secret
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.6"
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
      Layer = "40-platform"
    }
  }
}

# EKS 접속 정보는 20-eks outputs에서 받고, 토큰은 실행할 때마다 `aws eks get-token`으로 새로 받는다
# (수명 15분짜리 토큰을 state에 남기지 않기 위해).
# --profile은 하드코딩하지 않는다. exec는 부모 프로세스의 환경 변수(Makefile이 export하는 AWS_PROFILE)를
# 물려받으므로 aws provider와 같은 자격 증명을 쓰고, 프로필 이름이 다른 사람이나 CI에서도 코드를 고칠 필요가 없다.
locals {
  eks_name = data.terraform_remote_state.eks.outputs.cluster_name
  eks_host = data.terraform_remote_state.eks.outputs.cluster_endpoint
  eks_ca   = base64decode(data.terraform_remote_state.eks.outputs.cluster_certificate_authority_data)
  eks_exec_args = [
    "eks", "get-token",
    "--cluster-name", local.eks_name,
    "--region", var.region,
    "--output", "json",
  ]
}

provider "kubernetes" {
  host                   = local.eks_host
  cluster_ca_certificate = local.eks_ca

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = local.eks_exec_args
  }
}

# helm provider 3.x는 kubernetes/exec를 블록이 아니라 객체 속성으로 받는다
provider "helm" {
  kubernetes = {
    host                   = local.eks_host
    cluster_ca_certificate = local.eks_ca

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = local.eks_exec_args
    }
  }
}
