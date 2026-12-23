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
