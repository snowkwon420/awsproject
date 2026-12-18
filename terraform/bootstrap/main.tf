# 상시 유지 레이어 (destroy 하지 않음)
# TODO(Phase 0)
# - S3 awsproject-tfstate-<account_id> (versioning, SSE, public access block)
# - ECR retail-store-sample-{ui,catalog,cart,orders,checkout} + lifecycle(최근 10개)
# - GitHub OIDC provider + 역할 (ECR push 권한, var.github_repos 로 sub 제한)
# - aws_budgets_budget: 월 $50 / $100 알림 → var.budget_email
