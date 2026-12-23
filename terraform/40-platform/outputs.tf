output "argocd_access" {
  description = "ArgoCD UI 접속 방법 (계약 §2)"
  value       = <<-EOT
    # 1) kubeconfig
    aws eks update-kubeconfig --name ${local.eks_name} --region ${var.region}
    # 2) 초기 admin 비밀번호 (사용자 admin)
    kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
    # 3) UI: https://localhost:8080 (자체 서명 인증서 경고는 무시)
    kubectl -n argocd port-forward svc/argocd-server 8080:443
    # 4) 동기화 상태
    kubectl -n argocd get applications
  EOT
}
