# Phase 3에서 fork 레포의 GHA가 빌드한 이미지를 올릴 저장소
resource "aws_ecr_repository" "app" {
  for_each = toset(local.ecr_services)

  name = "retail-store-sample-${each.key}"

  # GitOps는 커밋 SHA 태그로 배포 버전을 고정한다. 같은 태그를 다른 이미지로 덮어쓰면
  # Git에 적힌 버전과 실제 실행 이미지가 달라지므로 태그 덮어쓰기를 금지한다
  image_tag_mutability = "IMMUTABLE"

  # 이미지가 남아 있으면 삭제가 실패하게 둔다 (실수로 지워도 이미지는 보호됨)
  force_delete = false

  # push할 때마다 기본(무료) 취약점 스캔을 돌린다
  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

# 저장 용량 비용을 묶어 두기 위해 저장소마다 최근 이미지 10개만 남긴다 (docs/03-cost-guardrails.md)
resource "aws_ecr_lifecycle_policy" "app" {
  for_each = aws_ecr_repository.app

  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last 10 images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
