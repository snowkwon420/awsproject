# 설계: docs/01-phase1-architecture.md §7, §9
# TODO(Phase 1)
# - SG: mysql(3306) / postgres(5432) / valkey(6379) / mq(5671) ← 20-eks node_security_group_id
# - RDS MySQL 8.x   catalog  db.t4g.micro, multi_az = var.multi_az, skip_final_snapshot
# - RDS PostgreSQL  orders   db.t4g.micro
# - DynamoDB retail-carts  PAY_PER_REQUEST, hash_key id, GSI idx_global_customerId(customerId)
# - ElastiCache Valkey cache.t4g.micro x1, transit_encryption 끔
# - Amazon MQ RabbitMQ mq.t3.micro SINGLE_INSTANCE
# - random_password → Secrets Manager retail/catalog-db, retail/orders-db, retail/orders-mq
#   (recovery_window_in_days = 0)
# - IAM 정책: carts → DynamoDB 테이블/인덱스 (20-eks의 Pod Identity 역할에 연결)
