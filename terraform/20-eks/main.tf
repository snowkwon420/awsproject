# 설계: docs/01-phase1-architecture.md §5, §8
# TODO(Phase 1)
# - module "eks" (terraform-aws-modules/eks/aws)
#   - kubernetes_version = var.cluster_version  (표준 지원 N-1)
#   - authentication_mode = "API", enable_cluster_creator_admin_permissions = true
#   - endpoint public(var.admin_cidrs) + private
#   - addons: vpc-cni(ENABLE_PREFIX_DELEGATION), coredns, kube-proxy,
#             eks-pod-identity-agent, aws-ebs-csi-driver, metrics-server
#   - eks_managed_node_groups = { for k, v in var.node_groups : k => ... }  # blue/green
#       ami_type AL2023_ARM_64_STANDARD, capacity_type SPOT
# - Pod Identity 연결: carts, aws-load-balancer-controller, external-secrets, ebs-csi
