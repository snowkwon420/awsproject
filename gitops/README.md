# gitops

ArgoCD가 동기화하는 디렉터리. Terraform(40-platform)은 ArgoCD와 `bootstrap/root-app.yaml`만 설치하고, 나머지는 모두 여기서 관리한다. (ADR-004)

| 경로 | 내용 | sync-wave |
|---|---|---|
| `bootstrap/root-app.yaml` | app-of-apps 루트 | — |
| `platform/` | aws-load-balancer-controller, external-secrets, argo-rollouts, kube-prometheus-stack | -2 ~ -1 |
| `apps/retail-appset.yaml` | ApplicationSet (ui, catalog, carts, orders, checkout) | 0 |
| `apps/values/<svc>.yaml` | 서비스별 Helm values + ExternalSecret | |

공통 values 기준: replicaCount 2, PDB maxUnavailable 1, zone topologySpread, `secret.create: false`
