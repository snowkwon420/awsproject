# 설계: docs/01-phase1-architecture.md §7, §9 / 이름·outputs: docs/04-interface-contract.md
# 파일 구성: security_groups.tf, rds.tf, dynamodb.tf, elasticache.tf, mq.tf, secrets.tf
locals {
  network = data.terraform_remote_state.network.outputs
  eks     = data.terraform_remote_state.eks.outputs

  # 데이터 SG마다 열 포트. 출발지는 모두 EKS 노드 SG 하나다 (ADR-006)
  data_ports = {
    mysql    = 3306
    postgres = 5432
    valkey   = 6379
    mq       = 5671
  }

  # 앱이 쓰는 계정 이름. upstream 차트 values의 기본 username과 맞춘다
  catalog_db_username = "catalog"
  orders_db_username  = "orders"
  orders_mq_username  = "orders"

  # 비밀번호에 넣어도 되는 특수문자. 세 엔진 제약의 교집합에서 URL·셸·JDBC에서 문제를 일으키는 문자도 뺐다
  #   RDS MySQL/PostgreSQL: / ' " @ 공백 금지
  #   Amazon MQ RabbitMQ  : , : = 금지, 12자 이상, 서로 다른 문자 4개 이상
  #   추가로 뺀 것        : % (URL 인코딩), $ ` \ (셸 확장/이스케이프), & ; (URL 쿼리 구분자)
  password_special_chars = "!#*()-_+[]{}<>?"
}
