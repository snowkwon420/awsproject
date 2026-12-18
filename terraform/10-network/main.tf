# 설계: docs/01-phase1-architecture.md §4
# TODO(Phase 1)
# - module "vpc" (terraform-aws-modules/vpc/aws)
#   - cidr 10.0.0.0/16, azs a/b/c
#   - public  10.0.0.0/24, 10.0.1.0/24, 10.0.2.0/24   (kubernetes.io/role/elb=1)
#   - private 10.0.16.0/20, 10.0.32.0/20, 10.0.48.0/20 (kubernetes.io/role/internal-elb=1)
#   - database 10.0.3.0/24, 10.0.4.0/24, 10.0.5.0/24  (create_database_subnet_group)
#   - single_nat_gateway = true
# - Gateway 엔드포인트: s3, dynamodb (private 라우트 테이블)
