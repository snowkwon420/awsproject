# 설계: docs/01-phase1-architecture.md §8 (Pod Identity 연결)
# 파드가 AWS API를 부를 때 쓸 IAM 역할. IRSA와 달리 OIDC 공급자나 SA 어노테이션 없이
# "네임스페이스/서비스어카운트 ↔ 역할" 연결만 만들면 eks-pod-identity-agent가 자격 증명을 넣어 준다
# 신뢰 정책(pods.eks.amazonaws.com, sts:AssumeRole + sts:TagSession)은 모듈이 만든다

locals {
  # ESO가 읽을 수 있는 시크릿을 retail/* 경로로 제한한다 (30-data가 retail/catalog-db 등을 만든다)
  # Secrets Manager ARN 끝에는 랜덤 6자가 붙으므로 와일드카드로 끝낸다
  eso_secret_arn_pattern = "arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:${var.project}/*"

  # 연결(ns/sa)은 계약 §3 Kubernetes 표를 따른다
  pod_identities = {
    # carts → DynamoDB. 테이블은 30-data가 만들므로 여기서는 정책 없이 역할만 만들고 30-data가 정책을 붙인다 (계약 carts_role_name)
    carts = {
      name            = "${var.project}-carts"
      namespace       = "carts"
      service_account = "carts"
    }
    # orders → SQS 주문 이벤트 큐 (ADR-015). carts와 같이 역할만 만들고 큐를 만드는 30-data가 정책을 붙인다 (계약 orders_role_name)
    orders = {
      name            = "${var.project}-orders"
      namespace       = "orders"
      service_account = "orders"
    }
    # AWS Load Balancer Controller → ALB/TargetGroup 관리. 모듈에 내장된 공식 LBC 정책을 쓴다
    lbc = {
      name                            = "${var.project}-lbc"
      namespace                       = "kube-system"
      service_account                 = "aws-load-balancer-controller"
      attach_aws_lb_controller_policy = true
    }
    # External Secrets Operator → Secrets Manager 읽기 (아래 custom 정책)
    eso = {
      name            = "${var.project}-eso"
      namespace       = "external-secrets"
      service_account = "external-secrets"
    }
  }
}

# ESO 최소 권한: 설계 §8의 GetSecretValue, DescribeSecret만 retail/* 경로에 허용
data "aws_iam_policy_document" "eso" {
  statement {
    sid       = "ReadRetailSecrets"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = [local.eso_secret_arn_pattern]
  }
}

module "pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"

  for_each = local.pod_identities

  # 계약의 역할 이름(retail-carts 등)을 그대로 쓰도록 이름 뒤에 랜덤 접미사를 붙이지 않는다
  name            = each.value.name
  use_name_prefix = false

  attach_aws_lb_controller_policy = try(each.value.attach_aws_lb_controller_policy, false)

  # ESO만 위의 최소 권한 정책을 붙인다
  attach_custom_policy    = each.key == "eso"
  source_policy_documents = each.key == "eso" ? [data.aws_iam_policy_document.eso.json] : []

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = each.value.namespace
      service_account = each.value.service_account
    }
  }
}

# EBS CSI 컨트롤러 역할. 연결(kube-system/ebs-csi-controller-sa)은 main.tf의 aws-ebs-csi-driver 애드온이 만든다
# 애드온이 이 역할 ARN을 참조하고 위 연결들은 클러스터 이름을 참조하므로, 같은 for_each에 두지 않고 따로 뺀다
module "pod_identity_ebs_csi" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"

  name            = "${var.project}-ebs-csi"
  use_name_prefix = false

  # 설계 §8: AWS 관리형 정책 AmazonEBSCSIDriverPolicy를 그대로 쓴다
  additional_policy_arns = {
    AmazonEBSCSIDriverPolicy = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
  }
}
