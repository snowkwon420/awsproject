# catalog(MySQL)와 orders(PostgreSQL)의 공통 설정. 자주 만들고 지우는 실습 환경 기준이다 (설계 §7)
locals {
  rds_common = {
    instance_class    = "db.t4g.micro"
    allocated_storage = 20
    storage_type      = "gp3"
  }
}

# catalog 서비스(Go)용 MySQL
# 8.4: 8.0은 2026-07-31에 표준 지원이 끝나 지금 만들면 연장 지원 요금이 붙는다. 8.4 LTS는 2029-07-31까지 표준 지원
resource "aws_db_instance" "catalog" {
  identifier     = "${var.project}-catalog"
  engine         = "mysql"
  engine_version = "8.4"
  instance_class = local.rds_common.instance_class

  allocated_storage = local.rds_common.allocated_storage
  storage_type      = local.rds_common.storage_type
  storage_encrypted = true

  db_name  = "catalog"
  username = local.catalog_db_username
  password = random_password.this["catalog_db"].result

  db_subnet_group_name   = local.network.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.data["mysql"].id]
  publicly_accessible    = false
  multi_az               = var.multi_az

  # 메이저 버전만 고정하고 마이너는 RDS가 올리게 둔다. 정확한 마이너를 적으면 자동 업그레이드 뒤 plan에서 다운그레이드 diff가 생긴다
  auto_minor_version_upgrade = true
  # 표준 지원이 끝난 버전이 연장 지원(유료)으로 넘어가지 않게 막는다. 대신 지원 종료 시 자동 업그레이드된다
  engine_lifecycle_support = "open-source-rds-extended-support-disabled"

  backup_retention_period  = 1
  skip_final_snapshot      = true
  deletion_protection      = false
  delete_automated_backups = true
  apply_immediately        = true
}

# orders 서비스(Java)용 PostgreSQL
# 16: 설계 §7과 upstream 차트(postgres 16.1)에 맞춘다. 2029-02-28까지 표준 지원
# 기본 파라미터 그룹은 rds.force_ssl=1이라 TLS 연결만 받는다. PostgreSQL JDBC 기본값(sslmode=prefer)이면 TLS로 붙는다
resource "aws_db_instance" "orders" {
  identifier     = "${var.project}-orders"
  engine         = "postgres"
  engine_version = "16"
  instance_class = local.rds_common.instance_class

  allocated_storage = local.rds_common.allocated_storage
  storage_type      = local.rds_common.storage_type
  storage_encrypted = true

  db_name  = "orders"
  username = local.orders_db_username
  password = random_password.this["orders_db"].result

  db_subnet_group_name   = local.network.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.data["postgres"].id]
  publicly_accessible    = false
  multi_az               = var.multi_az

  auto_minor_version_upgrade = true
  engine_lifecycle_support   = "open-source-rds-extended-support-disabled"

  backup_retention_period  = 1
  skip_final_snapshot      = true
  deletion_protection      = false
  delete_automated_backups = true
  apply_immediately        = true
}
