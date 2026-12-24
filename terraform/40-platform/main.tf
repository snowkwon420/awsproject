# 설계: docs/01-phase1-architecture.md §12, ADR-004, ADR-011
# Terraform이 설치하는 클러스터 내부 리소스는 ArgoCD + cluster secret + 루트 Application까지만.
# 나머지(LBC, ESO, Rollouts, 모니터링, 앱)는 ArgoCD가 gitops/에서 설치한다.

locals {
  network = data.terraform_remote_state.network.outputs
  data    = data.terraform_remote_state.data.outputs

  # 루트 Application은 Git의 YAML을 그대로 읽어 argocd-apps 차트 값으로 넘긴다 (정의는 한 곳에만)
  root_app = yamldecode(file("${path.module}/../../gitops/bootstrap/root-app.yaml"))
}

# destroy 때 Terraform이 네임스페이스 삭제까지 기다리게 하려고 helm create_namespace 대신 직접 만든다
resource "kubernetes_namespace_v1" "argocd" {
  metadata {
    name = "argocd"
  }

  timeouts {
    delete = "10m"
  }
}

resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version
  namespace  = kubernetes_namespace_v1.argocd.metadata[0].name

  values = [file("${path.module}/values/argocd.yaml")]

  # CRD와 컨트롤러가 준비된 뒤에 루트 Application을 만들기 위해 Ready까지 기다린다
  wait    = true
  timeout = 600
}

# GitOps Bridge (ADR-011, 계약 §4): Terraform 값을 annotation에 담아 ApplicationSet cluster generator로 넘긴다.
# server가 https://kubernetes.default.svc인 secret을 만들면 ArgoCD 기본 in-cluster 정의를 대체한다
# (같은 server의 클러스터가 둘이 되지 않는다). 기본 in-cluster에는 label이 없어서 selector로 고를 수 없기 때문에 필요하다.
resource "kubernetes_secret_v1" "in_cluster" {
  metadata {
    name      = "in-cluster"
    namespace = kubernetes_namespace_v1.argocd.metadata[0].name

    labels = {
      "argocd.argoproj.io/secret-type" = "cluster"
      "environment"                    = var.environment
    }

    annotations = merge(
      {
        aws_region              = var.region
        aws_account_id          = data.aws_caller_identity.current.account_id
        aws_cluster_name        = local.eks_name
        aws_vpc_id              = local.network.vpc_id
        catalog_db_endpoint     = local.data.catalog_db_endpoint
        orders_db_endpoint      = local.data.orders_db_endpoint
        carts_table_name        = local.data.carts_table_name
        checkout_redis_endpoint = local.data.checkout_redis_endpoint
        orders_queue_name       = local.data.orders_queue_name
      },
      # 선택 키: 값이 있을 때만 넣는다. ApplicationSet은 index + with로 읽어 ui Ingress에 붙인다 (TS-005)
      length(var.ui_inbound_cidrs) > 0 ? { ui_inbound_cidrs = join(",", var.ui_inbound_cidrs) } : {}
    )
  }

  data = {
    name   = "in-cluster"
    server = "https://kubernetes.default.svc"
    config = jsonencode({ tlsClientConfig = { insecure = false } })
  }

  depends_on = [helm_release.argocd]
}

# 루트 Application(app-of-apps). Application CRD가 argo-cd 릴리스에 들어 있어서,
# 같은 릴리스나 kubernetes_manifest(plan 때 CRD 필요)로는 첫 apply가 실패한다 → 별도 Helm 릴리스로 설치
resource "helm_release" "root_app" {
  name       = "argocd-root"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version
  namespace  = kubernetes_namespace_v1.argocd.metadata[0].name

  values = [yamlencode({
    applications = {
      (local.root_app.metadata.name) = merge(local.root_app.spec, {
        namespace        = local.root_app.metadata.namespace
        additionalLabels = try(local.root_app.metadata.labels, {})
      })
    }
  })]

  # cluster secret이 먼저 있어야 ApplicationSet이 처음부터 annotation을 읽는다
  depends_on = [helm_release.argocd, kubernetes_secret_v1.in_cluster]
}
