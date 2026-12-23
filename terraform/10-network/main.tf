# 설계: docs/01-phase1-architecture.md §4
# 서브넷 3계층(public / private / database) × AZ 3개 = 9개, NAT 1개, 무료 Gateway 엔드포인트 2개

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  # AZ 이름을 하드코딩하지 않고 a/b/c 순서로 앞에서 3개를 쓴다
  azs = slice(sort(data.aws_availability_zones.available.names), 0, 3)
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.project
  cidr = var.vpc_cidr
  azs  = local.azs

  # ALB와 NAT가 놓이는 곳. 작게(/24) 잡는다
  public_subnets = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"]
  # 노드와 파드가 놓이는 곳. VPC CNI prefix delegation이 /28 단위로 IP를 잡으므로 /20으로 넉넉히 둔다
  private_subnets = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"]
  # RDS, ElastiCache 등 데이터 계층 전용
  database_subnets = ["10.0.3.0/24", "10.0.4.0/24", "10.0.5.0/24"]

  # 30-data의 RDS가 이 이름(retail)으로 서브넷 그룹을 참조한다 (계약 database_subnet_group_name)
  create_database_subnet_group = true
  database_subnet_group_name   = var.project
  # DB 서브넷은 별도 라우트 테이블을 두고 인터넷·NAT 경로를 넣지 않는다 (밖으로 나갈 일이 없음)
  create_database_subnet_route_table     = true
  create_database_nat_gateway_route      = false
  create_database_internet_gateway_route = false

  # NAT는 시간당 요금 + 데이터 처리 요금이 붙어서 1개만 둔다 (첫 번째 public 서브넷 = AZ a, ADR-003)
  enable_nat_gateway     = true
  single_nat_gateway     = true
  one_nat_gateway_per_az = false

  # EKS 노드 등록, VPC 엔드포인트 사설 DNS에 필요하다
  enable_dns_hostnames = true
  enable_dns_support   = true

  # AWS Load Balancer Controller가 인터넷용 ALB를 놓을 서브넷을 찾는 태그
  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1"
  }

  # 내부용 로드밸런서를 놓을 서브넷 태그
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }

  # 기본 보안 그룹의 규칙을 모두 비운다 (리소스가 실수로 default SG를 쓰면 아무 통신도 안 되게)
  manage_default_security_group  = true
  default_security_group_ingress = []
  default_security_group_egress  = []
}

# S3·DynamoDB는 무료 Gateway 엔드포인트로 VPC 안에서 바로 보낸다
# private ECR 이미지 레이어(S3)와 carts의 DynamoDB 트래픽이 NAT 데이터 처리 요금을 타지 않게 하려는 것
module "vpc_endpoints" {
  source  = "terraform-aws-modules/vpc/aws//modules/vpc-endpoints"
  version = "6.9.0"

  vpc_id = module.vpc.vpc_id

  endpoints = {
    s3 = {
      service         = "s3"
      service_type    = "Gateway"
      route_table_ids = module.vpc.private_route_table_ids
      tags            = { Name = "${var.project}-s3" }
    }
    dynamodb = {
      service         = "dynamodb"
      service_type    = "Gateway"
      route_table_ids = module.vpc.private_route_table_ids
      tags            = { Name = "${var.project}-dynamodb" }
    }
  }
}
