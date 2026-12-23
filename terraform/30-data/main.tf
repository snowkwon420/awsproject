# 설계: docs/01-phase1-architecture.md §7, §9 / 이름·outputs: docs/04-interface-contract.md
# 파일 구성: security_groups.tf, rds.tf, dynamodb.tf, elasticache.tf, secrets.tf
# RabbitMQ는 Amazon MQ 대신 클러스터 안에서 orders 차트로 띄우므로 이 레이어에는 없다 (ADR-014)
locals {
  network = data.terraform_remote_state.network.outputs
  eks     = data.terraform_remote_state.eks.outputs

  # 데이터 SG마다 열 포트. 출발지는 모두 EKS 노드 SG 하나다 (ADR-006)
  data_ports = {
    mysql    = 3306
    postgres = 5432
    valkey   = 6379
  }

  # 앱이 쓰는 계정 이름. upstream 차트 values의 기본 username과 맞춘다
  catalog_db_username = "catalog"
  orders_db_username  = "orders"

  # 비밀번호에 넣어도 되는 특수문자. RDS 제약에 더해 URL·셸·JDBC에서 문제를 일으키는 문자도 뺐다
  #   RDS MySQL/PostgreSQL: / ' " @ 공백 금지
  #   추가로 뺀 것        : % (URL 인코딩), $ ` \ (셸 확장/이스케이프), & ; (URL 쿼리 구분자)
  password_special_chars = "!#*()-_+[]{}<>?"
}
