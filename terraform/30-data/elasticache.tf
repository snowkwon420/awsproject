# ElastiCache는 RDS용 DB 서브넷 그룹을 쓸 수 없어 같은 database 서브넷으로 따로 만든다
resource "aws_elasticache_subnet_group" "checkout" {
  name       = "${var.project}-checkout"
  subnet_ids = local.network.database_subnet_ids
}

# checkout 서비스(Node)의 세션·장바구니 캐시. Valkey는 Redis OSS와 프로토콜이 같고 노드 요금이 약 20% 싸다
# 노드 1개짜리도 replication group으로 만든다: Valkey는 CreateReplicationGroup 경로가 표준이고, multi_az를 켜면 복제본만 늘리면 된다
resource "aws_elasticache_replication_group" "checkout" {
  replication_group_id = "${var.project}-checkout"
  description          = "checkout cache (Valkey, cluster mode disabled)"

  engine = "valkey"
  # 9.2가 기본값이지만 한 단계 낮은 메이저의 최신(8.2)을 쓴다. 앱은 기본 명령만 써서 9.x 신기능이 필요 없다
  engine_version = "8.2"
  node_type      = "cache.t4g.micro"
  port           = local.data_ports.valkey

  num_cache_clusters         = var.multi_az ? 2 : 1
  automatic_failover_enabled = var.multi_az
  multi_az_enabled           = var.multi_az

  subnet_group_name  = aws_elasticache_subnet_group.checkout.name
  security_group_ids = [aws_security_group.data["valkey"].id]

  # 차트 기본값이 tls: false라 전송 암호화를 끈다. 저장 시 암호화는 추가 비용이 없어 켠다
  transit_encryption_enabled = false
  at_rest_encryption_enabled = true

  # 캐시라 스냅샷을 남기지 않는다
  snapshot_retention_limit = 0
  apply_immediately        = true
}
