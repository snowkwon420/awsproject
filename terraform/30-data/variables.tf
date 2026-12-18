variable "project" {
  type    = string
  default = "retail"
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "multi_az" {
  description = "데이터 계층 Multi-AZ 여부 (기본은 비용 절감을 위해 false)"
  type        = bool
  default     = false
}
