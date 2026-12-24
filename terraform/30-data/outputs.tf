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

output "orders_queue_name" {
  description = "orders 주문 이벤트 SQS 큐 이름 (ADR-015)"
  value       = aws_sqs_queue.orders_events.name
}

output "secret_names" {
  description = "Secrets Manager 시크릿 이름 (ESO ExternalSecret이 참조)"
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.name }
}
