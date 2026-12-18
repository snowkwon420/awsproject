# 설계: docs/01-phase1-architecture.md §12, ADR-004
# Terraform이 설치하는 클러스터 내부 리소스는 ArgoCD까지만.
# TODO(Phase 1)
# - helm/kubernetes provider (20-eks outputs 사용)
# - helm_release "argocd" (argo/argo-cd, 버전 고정)
# - 루트 Application: gitops/bootstrap/root-app.yaml
