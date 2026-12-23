output "state_bucket" {
  description = "다른 레이어가 backend로 쓰는 tfstate 버킷 이름"
  value       = aws_s3_bucket.tfstate.bucket
}

output "ecr_repository_urls" {
  description = "서비스 이름(ui, catalog, cart, orders, checkout) → ECR 저장소 URL"
  value       = { for svc, repo in aws_ecr_repository.app : svc => repo.repository_url }
}

output "github_actions_role_arn" {
  description = "GHA 워크플로의 aws-actions/configure-aws-credentials role-to-assume에 넣을 ARN"
  value       = aws_iam_role.github_actions.arn
}
