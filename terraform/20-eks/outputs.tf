# 이름과 형식은 docs/04-interface-contract.md §2 (20-eks)

output "cluster_name" {
  description = "EKS 클러스터 이름 (retail-eks)"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "API 서버 엔드포인트 (40-platform의 helm/kubernetes provider)"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "클러스터 CA 인증서 (base64)"
  value       = module.eks.cluster_certificate_authority_data
}

output "cluster_version" {
  description = "컨트롤 플레인 Kubernetes 버전 (Phase 2 업그레이드 기준점)"
  value       = module.eks.cluster_version
}

output "node_security_group_id" {
  description = "노드 공유 보안 그룹 ID (30-data 데이터 SG 인바운드 출발지)"
  value       = module.eks.node_security_group_id
}

output "carts_role_name" {
  description = "carts Pod Identity 역할 이름 (retail-carts). 30-data가 DynamoDB 정책을 붙인다"
  value       = module.pod_identity["carts"].iam_role_name
}

output "orders_role_name" {
  description = "orders Pod Identity 역할 이름 (retail-orders). 30-data가 SQS 정책을 붙인다 (ADR-015)"
  value       = module.pod_identity["orders"].iam_role_name
}

output "pod_identity_role_arns" {
  description = "Pod Identity 역할 ARN: carts, orders, lbc, eso, ebs_csi"
  value = merge(
    { for k, m in module.pod_identity : k => m.iam_role_arn },
    { ebs_csi = module.pod_identity_ebs_csi.iam_role_arn },
  )
}
