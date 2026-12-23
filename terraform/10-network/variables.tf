variable "project" {
  type    = string
  default = "retail"
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "vpc_cidr" {
  description = "VPC CIDR. 서브넷 CIDR은 main.tf에 고정되어 있으므로 바꾸려면 함께 고친다"
  type        = string
  default     = "10.0.0.0/16"
}
