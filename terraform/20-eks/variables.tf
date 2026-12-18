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
}

variable "admin_cidrs" {
  description = "EKS public endpoint 접근 허용 CIDR (내 IP/32)"
  type        = list(string)
}

variable "node_groups" {
  description = "Blue/Green 교체용 노드 그룹 맵. 업그레이드 시 새 키 추가 → drain → 기존 키 삭제"
  type = map(object({
    kubernetes_version = optional(string)
    instance_types     = optional(list(string), ["t4g.medium", "m6g.medium", "m7g.medium"])
    capacity_type      = optional(string, "SPOT")
    min_size           = optional(number, 3)
    desired_size       = optional(number, 3)
    max_size           = optional(number, 5)
  }))
  default = {
    blue = {}
  }
}
