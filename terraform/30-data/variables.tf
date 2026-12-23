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

# 서울 리전 RabbitMQ는 mq.t3.micro를 더 이상 주문할 수 없어(최소 mq.m7g.medium) 계획보다 비용이 약 5배 든다.
# 그래서 기본값을 두지 않고 사용자가 terraform.tfvars에서 직접 고르게 한다 (작업 일지 2026-12-23-infra-data-data-layer)
variable "mq_host_instance_type" {
  description = "Amazon MQ RabbitMQ 인스턴스 타입. aws mq describe-broker-instance-options --engine-type RABBITMQ 로 확인"
  type        = string

  validation {
    condition     = can(regex("^mq\\.(m7g|m5)\\.", var.mq_host_instance_type))
    error_message = "RabbitMQ에서 주문 가능한 mq.m7g.* 또는 mq.m5.* 타입이어야 합니다 (mq.t3.micro는 이제 ActiveMQ 전용)."
  }
}
