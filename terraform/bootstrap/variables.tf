variable "project" {
  type    = string
  default = "retail"
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "github_repos" {
  description = "OIDC로 AWS 역할을 맡을 수 있는 GitHub 레포 (owner/repo)"
  type        = list(string)
  default     = []
}

variable "budget_email" {
  description = "AWS Budgets 알림 수신 이메일"
  type        = string
}
