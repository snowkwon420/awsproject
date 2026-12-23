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
