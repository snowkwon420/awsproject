# GitHub Actions가 발급하는 OIDC 토큰을 AWS가 믿도록 등록한다 (액세스 키를 GitHub Secrets에 두지 않기 위해)
# 계정당 URL 하나만 만들 수 있다. thumbprint는 AWS가 GitHub의 신뢰 CA로 자체 검증하므로 지정하지 않는다
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  # sub 클레임 형식: repo:<owner>/<repo>:<context>. 레포 × 허용 컨텍스트 조합으로 만든다
  github_oidc_subjects = [
    for pair in setproduct(var.github_repos, var.github_oidc_sub_contexts) :
    "repo:${pair[0]}:${pair[1]}"
  ]
}

# 누가 이 역할을 맡을 수 있는지(신뢰 정책): 지정한 레포의 지정한 브랜치에서 온 토큰만 허용한다
data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # 토큰이 AWS STS용으로 발급된 것인지 확인
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # sub가 없으면 GitHub의 모든 레포가 이 역할을 맡을 수 있으므로 반드시 제한한다
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_oidc_subjects
    }
  }
}

# CI가 맡는 역할. 이름은 계약에 없으므로 var.project 접두사만 따른다
resource "aws_iam_role" "github_actions" {
  name               = "${var.project}-github-actions"
  description        = "GitHub Actions (OIDC) pushes images to ECR"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json

  lifecycle {
    # 레포 목록이 비어 있으면 sub 조건이 빈 값이 되어 역할을 맡을 수 없는 상태로 만들어진다
    precondition {
      condition     = length(var.github_repos) > 0
      error_message = "github_repos가 비어 있습니다. terraform.tfvars에 owner/repo를 지정하세요."
    }
  }
}

# 역할이 할 수 있는 일(권한 정책): 위 5개 저장소에 이미지 push만 허용한다
data "aws_iam_policy_document" "ecr_push" {
  # 로그인 토큰 발급은 저장소 단위로 제한할 수 없는 API라 Resource가 *여야 한다
  statement {
    sid       = "EcrLogin"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "EcrPush"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [for repo in aws_ecr_repository.app : repo.arn]
  }
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  name   = "ecr-push"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.ecr_push.json
}
