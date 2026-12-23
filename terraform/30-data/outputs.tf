# 형식은 docs/04-interface-contract.md §2. 차트 values에 그대로 넣을 수 있게 포트까지 붙인다

output "catalog_db_endpoint" {
  description = "catalog MySQL (host:3306)"
  value       = "${aws_db_instance.catalog.address}:${aws_db_instance.catalog.port}"
}

output "orders_db_endpoint" {
  description = "orders PostgreSQL (host:5432)"
  value       = "${aws_db_instance.orders.address}:${aws_db_instance.orders.port}"
}

output "carts_table_name" {
  description = "carts DynamoDB 테이블 이름"
  value       = aws_dynamodb_table.carts.name
}

output "checkout_redis_endpoint" {
  description = "checkout Valkey primary (host:6379)"
  value       = "${aws_elasticache_replication_group.checkout.primary_endpoint_address}:${aws_elasticache_replication_group.checkout.port}"
}

# Amazon MQ가 주는 엔드포인트가 이미 amqps://host:5671 형식이다
output "orders_mq_endpoint" {
  description = "orders RabbitMQ (amqps://host:5671)"
  value       = aws_mq_broker.orders.instances[0].endpoints[0]
}

output "secret_names" {
  description = "Secrets Manager 시크릿 이름 (ESO ExternalSecret이 참조)"
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.name }
}
