# 설계: docs/01-phase1-architecture.md §5, §8
# EKS 클러스터, 애드온 6개, blue/green 노드 그룹, 관리자 Access Entry, Pod Identity 역할 4개

locals {
  cluster_name = "${var.project}-eks"
  network      = data.terraform_remote_state.network.outputs
}

# ------------------------------------------------------------------------------
# 관리자 Access Entry 대상: IAM Identity Center 권한 세트 AdministratorAccess가 만든 역할
# 두 사람이 같은 권한 세트로 로그인하므로 이 역할 하나에 권한을 주면 누가 apply했든 둘 다 kubectl을 쓸 수 있다
# 역할 이름 끝의 해시는 계정마다 달라서 하드코딩하지 않고 찾는다
# ------------------------------------------------------------------------------
data "aws_iam_roles" "sso_admin" {
  name_regex  = "^AWSReservedSSO_${var.sso_admin_permission_set}_[0-9a-f]+$"
  path_prefix = "/aws-reserved/sso.amazonaws.com/"

  lifecycle {
    # 0개면 아무도 kubectl을 못 쓰는 클러스터가 되고, 2개 이상이면 어느 쪽인지 모호하다. plan 단계에서 막는다
    postcondition {
      condition     = length(self.arns) == 1
      error_message = "AWSReservedSSO_${var.sso_admin_permission_set}_* 역할이 정확히 1개여야 합니다. Identity Center 권한 세트가 이 계정에 할당되었는지 확인하세요."
    }
  }
}

locals {
  # Access Entry의 principal_arn은 경로(/aws-reserved/sso.amazonaws.com/<region>/)가 들어간 역할 ARN을 그대로 받는다
  # (EKS 문서: "If the ARN is for an IAM role, it can include a path". 경로 금지는 aws-auth ConfigMap 시절 제약)
  sso_admin_role_arns = sort(tolist(data.aws_iam_roles.sso_admin.arns))
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name               = local.cluster_name
  kubernetes_version = var.cluster_version

  vpc_id = local.network.vpc_id
  # 노드와 컨트롤 플레인 ENI 모두 private 서브넷에 둔다
  subnet_ids = local.network.private_subnet_ids

  # 노트북의 kubectl은 public 엔드포인트(허용 IP만), 노드는 VPC 안의 private 엔드포인트로 붙는다
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.admin_cidrs
  endpoint_private_access      = true

  # 지정하지 않으면 AWS 기본값 EXTENDED가 적용되어, 표준 지원이 끝나면 연장 지원 요금(6배)으로 자동 전환된다
  # STANDARD면 표준 지원 종료 시 자동 업그레이드된다 (docs/03-cost-guardrails.md, 설계 §5 "연장 지원 사용 금지")
  upgrade_policy = {
    support_type = "STANDARD"
  }

  # Pod Identity만 쓰므로 IRSA용 OIDC 공급자를 만들지 않는다
  # 설계 §15의 대안(앱 SDK가 Pod Identity를 지원하지 않아 IRSA로 대체)을 택할 때만 true로 켠다
  enable_irsa = false

  # aws-auth ConfigMap 대신 EKS API(Access Entries)로만 인증을 관리한다
  authentication_mode = "API"

  # 클러스터를 만든 "세션" 기준으로 권한을 주면 누가 apply했는지에 따라 결과가 달라진다
  # 아래 access_entries에서 SSO 역할에 명시적으로 주므로 끈다 (같은 역할이면 중복 entry 생성 오류도 남)
  enable_cluster_creator_admin_permissions = false

  access_entries = {
    sso_admin = {
      principal_arn = one(local.sso_admin_role_arns)
      policy_associations = {
        cluster_admin = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  # 컨트롤 플레인 로그는 기본 끔 (CloudWatch 비용). 필요할 때 ["audit"]로 켠다 (설계 §5)
  # 모듈 기본값은 audit/api/authenticator 3종이 켜져 있으므로 명시적으로 덮어쓴다
  enabled_log_types                      = var.cluster_log_types
  create_cloudwatch_log_group            = length(var.cluster_log_types) > 0
  cloudwatch_log_group_retention_in_days = 3

  # 모듈 기본값은 고객 관리형 KMS 키(월 $1, 삭제 대기 7~30일)를 만들어 Secret을 암호화한다
  # EKS는 1.28+에서 모든 Kubernetes API 데이터를 AWS 소유 키로 기본 envelope 암호화하므로,
  # 매일 만들고 지우는 학습 클러스터에서는 별도 키를 만들지 않는다
  create_kms_key    = false
  encryption_config = null

  # 애드온 버전은 클러스터 버전의 EKS 기본 버전을 쓴다 (most_recent = false, 설계 §5).
  # 모듈 기본값은 most_recent = true라 apply 시점마다 버전이 달라질 수 있다
  addons = {
    # 노드가 Ready가 되려면 CNI가 먼저 있어야 해서 노드 그룹보다 먼저 만든다 (before_compute)
    # prefix delegation: ENI 슬롯마다 IP 1개 대신 /28(16개)을 받아 작은 인스턴스의 파드 수 제한을 늘린다
    vpc-cni = {
      before_compute = true
      most_recent    = false
      configuration_values = jsonencode({
        env = {
          ENABLE_PREFIX_DELEGATION = "true"
          WARM_PREFIX_TARGET       = "1"
        }
      })
    }
    # Pod Identity 자격 증명을 파드에 넣어 주는 DaemonSet. 파드가 뜨기 전에 있어야 한다
    eks-pod-identity-agent = {
      before_compute = true
      most_recent    = false
    }
    kube-proxy = { most_recent = false }
    coredns    = { most_recent = false }
    # Prometheus PV(gp3)용. 컨트롤러 SA와 역할 연결을 애드온 생성과 함께 해서 첫 기동부터 자격 증명을 받게 한다
    aws-ebs-csi-driver = {
      most_recent = false
      pod_identity_association = [{
        role_arn        = module.pod_identity_ebs_csi.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
    # HPA와 kubectl top용 (EKS 커뮤니티 애드온)
    metrics-server = { most_recent = false }
  }

  # Blue/Green 노드 그룹: 업그레이드할 때 var.node_groups에 새 키를 추가 → drain → 기존 키 삭제
  eks_managed_node_groups = {
    for name, ng in var.node_groups : name => {
      # 계약: 노드 그룹 이름 = var.node_groups의 키 (blue, green). 접두사 없이 정확한 이름을 쓴다
      name            = name
      use_name_prefix = false

      # 키별로 버전을 따로 둘 수 있게 해서 green만 새 버전으로 올릴 수 있다
      kubernetes_version = coalesce(ng.kubernetes_version, var.cluster_version)

      # 모듈 기본값(use_latest_ami_release_version = true)은 plan마다 SSM의 최신 AMI 릴리스를 읽어서,
      # AWS가 새 AMI를 내면 아무 plan에나 노드 교체가 끼어든다 (Phase 2 리허설·업그레이드 중 의도치 않은 drain)
      # false면 생성 시점의 최신 AMI로 만들고 이후에는 바뀌지 않는다. 특정 릴리스로 맞출 때만 ami_release_version을 준다
      use_latest_ami_release_version = false
      ami_release_version            = ng.ami_release_version

      # Graviton(arm64) + AL2023. x86보다 같은 성능에 싸다
      ami_type       = "AL2023_ARM_64_STANDARD"
      instance_types = ng.instance_types
      # Spot: 온디맨드 대비 크게 싸다. 여러 타입을 섞어 회수 위험을 분산한다
      capacity_type = ng.capacity_type

      min_size     = ng.min_size
      max_size     = ng.max_size
      desired_size = ng.desired_size

      # 노드 루트 디스크 gp3 20GiB (모듈이 만드는 launch template에서 지정)
      block_device_mappings = {
        root = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = 20
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }

      labels = {
        "node-group" = name
      }
    }
  }

}
