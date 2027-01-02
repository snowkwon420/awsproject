# gitops

ArgoCD가 동기화하는 디렉터리. Terraform(40-platform)은 ArgoCD, cluster secret, `bootstrap/root-app.yaml`만 설치하고, 나머지는 모두 여기서 관리한다. (ADR-004)

## 구조와 sync-wave

루트 앱은 `platform/`과 `apps/`의 **최상위 파일만** 읽는다(recurse 안 함). 하위 디렉터리는 각 Application이 직접 참조한다.

| 경로 | 종류 | 내용 | sync-wave |
|---|---|---|---|
| `bootstrap/root-app.yaml` | Application | app-of-apps 루트 (finalizer 없음) | — |
| `platform/aws-load-balancer-controller.yaml` | ApplicationSet | LBC 3.8.0 (clusterName/region/vpcId를 annotation에서) | -2 |
| `platform/external-secrets.yaml` | Application | ESO 2.15.0 | -2 |
| `platform/argo-rollouts.yaml` | Application | Argo Rollouts 2.44.2 (Phase 3용) | -2 |
| `platform/external-secrets-store.yaml` | ApplicationSet | `ClusterSecretStore aws-secrets-manager` (`platform/charts/cluster-secret-store`, region을 annotation에서) | -1 |
| `platform/kube-prometheus-stack.yaml` | Application | kube-prometheus-stack 96.9.4 + gp3 StorageClass(`platform/manifests/`) | -1 |
| `apps/retail-appset.yaml` | ApplicationSet | 서비스 5개 (ui, catalog, carts, orders, checkout), upstream 1.6.3 fork (`gitops/charts`, ADR-016) | 0 |
| `apps/values/common.yaml`, `apps/values/<svc>.yaml` | Helm values | 공통 → 서비스별 순서로 적용 | |
| `apps/external-secrets/*.yaml` | ExternalSecret | `catalog-db`, `orders-db`. 서비스 Application 안에서 wave -1 | |
| `apps/charts/service-extras/` | 로컬 Helm 차트 | 차트 values로 못 만드는 보조 리소스. 지금은 `carts/carts-config` ConfigMap(AWS_REGION 포함) | 서비스 Application 안에서 wave -1 |
| `apps/rollouts/` | | cicd 담당 (Phase 3) | |

- 하위 Application이 Healthy가 될 때까지 다음 wave로 넘어가지 않게, argocd-cm에 `argoproj.io/Application` health check를 넣었다 (`terraform/40-platform/values/argocd.yaml`).
- ApplicationSet은 health 판정이 없어서 바로 다음 wave로 넘어간다. LBC가 늦게 떠도 Application의 retry가 흡수한다.

## 값 주입 (GitOps Bridge)

Terraform이 만드는 값(엔드포인트, VPC ID 등)은 ArgoCD cluster secret `in-cluster`의 annotation으로 받는다 (ADR-011, `docs/04-interface-contract.md` §4). values 파일에 직접 적지 않는다. ApplicationSet은 모두 `goTemplate: true` + `missingkey=error`.

공통 values 기준: replicaCount 2, PDB maxUnavailable 1 (차트 기본 `minAvailable: 2`는 null로 지움), zone topologySpread, CPU/메모리 requests, DB 비밀번호는 `secret.create: false` + ESO. orders 메시징은 SQS(ADR-015): 차트 ConfigMap 대신 service-extras가 orders-config를 만든다.

## 삭제 순서 (`make down`)

모든 하위 Application과 ApplicationSet이 만드는 Application에는 `resources-finalizer.argocd.argoproj.io`가 있다(지우면 리소스도 지움). 루트에는 없다.

1. 루트 앱 삭제 → 하위 앱은 그대로 남고, 더 이상 다시 만들어지지 않는다
2. `retail` ApplicationSet을 foreground로 삭제 → 서비스 Application 5개 → ui Ingress 삭제 → LBC가 ALB/TargetGroup 정리
3. Ingress가 하나도 남지 않았는지 확인 (남았으면 멈춘다)
4. 나머지 ApplicationSet/Application 삭제 (LBC, ESO, Rollouts, Prometheus). Prometheus PVC는 retention policy로 함께 지워진다
5. Terraform destroy 40 → 30 → 20 → 10

## 서비스 차트 (ADR-016)
서비스 5개는 upstream OCI가 아니라 `gitops/charts/`(upstream 1.6.3 fork)를 쓴다. preStop·grace·rollout 전략을 values로 받기 위해서다. 자세한 내용: [charts/README.md](charts/README.md)
