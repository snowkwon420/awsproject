# 앱 계정 3개의 비밀번호와 Secrets Manager 시크릿 (ADR-007)
# ESO가 retail/* 시크릿을 읽어 K8s Secret(catalog-db, orders-db, orders-rabbitmq)으로 만든다
locals {
  credentials = {
    catalog_db = { name = "${var.project}/catalog-db", username = local.catalog_db_username }
    orders_db  = { name = "${var.project}/orders-db", username = local.orders_db_username }
    orders_mq  = { name = "${var.project}/orders-mq", username = local.orders_mq_username }
  }
}

# 32자: MySQL 최대 41자, RabbitMQ 최소 12자 사이. 문자 종류별 최소 개수로 "서로 다른 문자 4개 이상"(MQ) 조건도 항상 만족한다
resource "random_password" "this" {
  for_each = local.credentials

  length           = 32
  special          = true
  override_special = local.password_special_chars
  min_lower        = 4
  min_upper        = 4
  min_numeric      = 4
  min_special      = 2
}

# recovery_window_in_days = 0: destroy 직후 같은 이름으로 다시 만들 수 있게 바로 삭제한다 (기본 30일 대기)
resource "aws_secretsmanager_secret" "this" {
  for_each = local.credentials

  name                    = each.value.name
  description             = "${each.key} credentials (managed by terraform/30-data)"
  recovery_window_in_days = 0
}

# 값은 계약대로 {"username","password"} JSON. 엔드포인트는 민감하지 않아 cluster secret annotation으로 따로 전달한다
resource "aws_secretsmanager_secret_version" "this" {
  for_each = local.credentials

  secret_id = aws_secretsmanager_secret.this[each.key].id
  secret_string = jsonencode({
    username = each.value.username
    password = random_password.this[each.key].result
  })
}
