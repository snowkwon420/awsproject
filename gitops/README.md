# gitops

ArgoCD가 동기화하는 디렉터리. Terraform(40-platform)은 ArgoCD와 `bootstrap/root-app.yaml`만 설치하고, 나머지는 모두 여기서 관리한다. (ADR-004)

| 경로 | 내용 | sync-wave |
|---|---|---|
| `bootstrap/root-app.yaml` | app-of-apps 루트 | — |
| `platform/` | aws-load-balancer-controller, external-secrets, argo-rollouts, kube-prometheus-stack | -2 ~ -1 |
| `apps/retail-appset.yaml` | ApplicationSet (ui, catalog, carts, orders, checkout) | 0 |
| `apps/values/<svc>.yaml` | 서비스별 Helm values + ExternalSecret | |

Terraform이 만드는 값(엔드포인트, VPC ID 등)은 ArgoCD cluster secret의 annotation으로 받는다 (ADR-011, `docs/04-interface-contract.md` §4). values 파일에 직접 적지 않는다.

공통 values 기준: replicaCount 2, PDB maxUnavailable 1, zone topologySpread, `secret.create: false`
