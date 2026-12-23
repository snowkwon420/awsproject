variable "project" {
  type    = string
  default = "retail"
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "environment" {
  description = "cluster secret의 environment label. ApplicationSet selector가 이 값으로 클러스터를 고른다 (계약 §4)"
  type        = string
  default     = "dev"
}

variable "ui_inbound_cidrs" {
  description = "ui ALB 출발지 제한 CIDR. 비어 있지 않으면 annotation ui_inbound_cidrs로 넘겨 Ingress inbound-cidrs에 쓴다"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.ui_inbound_cidrs : can(cidrhost(c, 0))])
    error_message = "ui_inbound_cidrs의 각 값은 CIDR 형식이어야 한다 (예: 203.0.113.10/32)."
  }
}

variable "argocd_chart_version" {
  description = "argo/argo-cd 차트 버전 (ArgoCD v3.6.7)"
  type        = string
  default     = "10.20.13"
}

variable "argocd_apps_chart_version" {
  description = "argo/argocd-apps 차트 버전 (루트 Application 설치용)"
  type        = string
  default     = "2.0.10"
}
