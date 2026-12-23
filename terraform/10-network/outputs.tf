# 이름과 형식은 docs/04-interface-contract.md §2 (10-network)

output "vpc_id" {
  description = "VPC ID (20-eks, 30-data, 40-platform의 LBC vpcId)"
  value       = module.vpc.vpc_id
}

output "vpc_cidr_block" {
  description = "VPC CIDR (30-data에서 필요하면 사용)"
  value       = module.vpc.vpc_cidr_block
}

output "azs" {
  description = "사용하는 AZ 3개"
  value       = module.vpc.azs
}

output "public_subnet_ids" {
  description = "public 서브넷 3개 (ALB는 태그로 찾으므로 참고용)"
  value       = module.vpc.public_subnets
}

output "private_subnet_ids" {
  description = "private 서브넷 3개 (EKS 노드, 컨트롤 플레인 ENI)"
  value       = module.vpc.private_subnets
}

output "database_subnet_ids" {
  description = "database 서브넷 3개 (30-data의 ElastiCache 등)"
  value       = module.vpc.database_subnets
}

output "database_subnet_group_name" {
  description = "RDS DB 서브넷 그룹 이름 (retail)"
  value       = module.vpc.database_subnet_group_name
}
