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

  validation {
    condition     = alltrue([for r in var.github_repos : can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", r))])
    error_message = "github_repos는 owner/repo 형식이어야 하고 와일드카드(*)를 쓸 수 없습니다."
  }
}

variable "github_oidc_sub_contexts" {
  description = "sub 클레임 repo:<owner/repo>: 뒤에 허용할 컨텍스트. 기본은 main 브랜치 push만. 예: environment:prod, ref:refs/tags/v*"
  type        = list(string)
  default     = ["ref:refs/heads/main"]

  validation {
    condition     = length(var.github_oidc_sub_contexts) > 0 && !contains(var.github_oidc_sub_contexts, "*")
    error_message = "최소 하나가 필요하고, '*' 하나만 쓰면 레포의 모든 브랜치·PR이 역할을 맡게 되므로 막습니다."
  }
}
