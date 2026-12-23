# orders 서비스의 주문 이벤트 브로커 (Amazon MQ for RabbitMQ, AMQPS 5671)
# 서울 리전 RabbitMQ 최소 사양이 mq.m7g.medium이라 인스턴스 타입은 변수로 받는다 (variables.tf 주석 참고)
resource "aws_mq_broker" "orders" {
  broker_name = "${var.project}-orders-mq"

  engine_type = "RabbitMQ"
  # 4.3이 최신이지만 한 단계 낮은 4.2를 쓴다. RabbitMQ 3.13+는 major.minor만 적고 패치는 자동 적용된다
  engine_version             = "4.2"
  auto_minor_version_upgrade = true
  host_instance_type         = var.mq_host_instance_type

  # SINGLE_INSTANCE는 서브넷 1개, CLUSTER_MULTI_AZ는 서로 다른 AZ의 서브넷 3개가 필요하다
  deployment_mode     = var.multi_az ? "CLUSTER_MULTI_AZ" : "SINGLE_INSTANCE"
  subnet_ids          = var.multi_az ? slice(local.network.database_subnet_ids, 0, 3) : [local.network.database_subnet_ids[0]]
  security_groups     = [aws_security_group.data["mq"].id]
  publicly_accessible = false

  # RabbitMQ 브로커는 생성 시 관리자 사용자 1명만 받는다. 생성 뒤 비밀번호를 바꿔도 브로커에는 반영되지 않으므로 교체는 재생성으로 한다
  user {
    username = local.orders_mq_username
    password = random_password.this["orders_mq"].result
  }

  apply_immediately = true
}
