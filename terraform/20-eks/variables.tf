variable "project" {
  type    = string
  default = "retail"
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "cluster_version" {
  description = "표준 지원 버전 중 N-1. aws eks describe-cluster-versions 로 확인"
  type        = string

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.cluster_version))
    error_message = "cluster_version은 \"1.36\" 같은 형식이어야 합니다."
  }
}

variable "admin_cidrs" {
  description = "EKS public endpoint 접근 허용 CIDR 목록 (두 사람의 공인 IP/32)"
  type        = list(string)

  validation {
    # 0.0.0.0/0이나 넓은 대역이면 public endpoint를 사실상 인터넷에 여는 것이므로 /24보다 넓은 CIDR은 막는다
    condition = length(var.admin_cidrs) > 0 && alltrue([
      for c in var.admin_cidrs :
      can(cidrhost(c, 0)) && c != "0.0.0.0/0" && try(tonumber(split("/", c)[1]) >= 24, false)
    ])
    error_message = "admin_cidrs는 1개 이상의 유효한 CIDR이어야 하고, 각 항목은 /24 이상으로 좁아야 합니다(예: 203.0.113.10/32). 0.0.0.0/0은 허용하지 않습니다."
  }
}

variable "sso_admin_permission_set" {
  description = "클러스터 관리자 Access Entry를 줄 IAM Identity Center 권한 세트 이름 (AWSReservedSSO_<이름>_<hash> 역할을 찾는다)"
  type        = string
  default     = "AdministratorAccess"
}

variable "cluster_log_types" {
  description = "켤 컨트롤 플레인 로그 종류. 기본은 끔(비용). 감사가 필요할 때 [\"audit\"]"
  type        = list(string)
  default     = []
}

variable "node_groups" {
  description = "Blue/Green 교체용 노드 그룹 맵. 업그레이드 시 새 키 추가 → drain → 기존 키 삭제"
  type = map(object({
    kubernetes_version = optional(string)
    # 비우면 생성 시점의 최신 AMI를 쓰고 고정된다 (main.tf use_latest_ami_release_version = false)
    ami_release_version = optional(string)
    instance_types      = optional(list(string), ["t4g.medium", "m6g.medium", "m7g.medium"])
    capacity_type       = optional(string, "SPOT")
    min_size            = optional(number, 3)
    desired_size        = optional(number, 3)
    max_size            = optional(number, 5)
  }))
  default = {
    blue = {}
  }

  validation {
    condition     = length(var.node_groups) > 0
    error_message = "node_groups에는 최소 1개의 노드 그룹이 있어야 합니다."
  }
}
