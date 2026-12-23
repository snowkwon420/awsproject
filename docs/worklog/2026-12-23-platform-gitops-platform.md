---
title: "2026-12-23-platform-gitops-platform"
type: worklog
phase: 1
tags:
  - worklog
  - eks
  - argocd
  - gitops
date: 2026-12-23
---

# 2026-12-23 · 40-platform(ArgoCD, GitOps Bridge)과 gitops/ 작성 (platform-gitops, Wave 1)

## 🎯 목표
- 40-platform: remote_state(network/eks/data), helm/kubernetes provider, ArgoCD 설치, cluster secret(annotation/label), 루트 Application
- gitops/platform: LBC, ESO(+ClusterSecretStore), Argo Rollouts, kube-prometheus-stack을 sync-wave 순서로
- gitops/apps: ApplicationSet(cluster generator로 annotation 주입), 서비스 5개 values, ExternalSecret
- `make down` 정리 순서 설계 (ALB 고아 방지)
- 클러스터가 없으므로 검증은 `terraform validate`, `helm template`, YAML 파싱까지

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| upstream 차트 5개를 OCI에서 받아 `values.yaml`과 `templates/`를 직접 읽음 (`helm pull oci://public.ecr.aws/aws-containers/retail-store-sample-<svc>-chart --version 1.6.3`) | ✅ 키 확인 (아래 표) |
| 플랫폼 차트 버전 확인 (`helm search repo -l`, `gh api .../releases`) | ✅ |
| 40-platform 작성, `terraform fmt`/`init -backend=false`/`validate`, providers lock(4개 플랫폼) | ✅ |
| gitops 매니페스트 작성, YAML 18개 파싱(pyyaml) + ApplicationSet `goTemplate`/`missingkey=error` 자동 확인 | ✅ |
| 서비스 차트 5개를 `-f common.yaml -f <svc>.yaml -f <annotation 주입 결과>`로 `helm template` | ✅ (PDB 문제 발견 → 해결, TS-draft) |
| 플랫폼 차트 6개(argo-cd, LBC, ESO, rollouts, kps, cluster-secret-store) valuesObject로 `helm template --kube-version 1.36.0` | ✅ |
| 렌더링된 이미지 19개 arm64 확인 (`docker manifest inspect`) | ✅ 모두 arm64 포함 |
| ADR-014 반영 (Amazon MQ → orders 차트 내장 RabbitMQ) | ✅ annotation `orders_mq_endpoint`, ExternalSecret `orders-rabbitmq` 제거 |

```text
$ terraform validate
Success! The configuration is valid.

$ bash render.sh   # 서비스 차트 렌더링
rendered ui: 7 objects (ConfigMap, Deployment, Ingress, Pod(test), PodDisruptionBudget, Service, ServiceAccount)
rendered catalog: 6 objects
rendered carts: 6 objects
rendered orders: 9 objects (+ Secret orders-rabbitmq(빈 값), Service 2, StatefulSet rabbitmq)
rendered checkout: 6 objects
```

### 고른 버전과 이유
| 대상 | 버전 | 이유 |
|---|---|---|
| argo/argo-cd | **10.20.13** (ArgoCD v3.6.7) | 최신 안정. v3.7.0은 아직 rc1 |
| argo/argocd-apps | **2.0.10** | 루트 Application을 별도 Helm 릴리스로 설치 (아래 결정 2) |
| eks/aws-load-balancer-controller | **3.8.0** (v3.8.0) | 최신 안정. Pod Identity는 v2.7.0부터 지원 |
| external-secrets | **2.15.0** | 3.0.0이 5일 전(12-18)에 나온 메이저이고 `fix!:` 표시된 breaking 변경(target rendering, ownership)이 있다. 첫 주의 메이저는 피하고 한 달 된 2.15.0으로 시작. Phase 2 이후 올리는 연습 대상 |
| argo/argo-rollouts | **2.44.2** (v1.11.0) | 최신 안정 |
| kube-prometheus-stack | **96.9.4** (operator v0.96.0) | 최신 안정 |
| retail-store-sample-*-chart | **1.6.3** | upstream 최신 릴리스(v1.6.3, 2026-09-25). 이미지 태그도 차트 버전을 따라감 |
| RabbitMQ 이미지 | **3.13.7-management** | 차트 기본은 떠다니는 태그 `3-management`. 두 태그의 인덱스 digest가 같은 것을 확인하고 정확한 태그로 고정 |
| hashicorp/helm, kubernetes | **~> 3.3** (3.3.0), **~> 3.6** (3.6.0) | 최신. kubernetes 4.0은 beta라 제외 |

### upstream 차트에서 확인한 키 (추측 아님)
| 서비스 | 키 | 비고 |
|---|---|---|
| 공통 | `replicaCount`, `podDisruptionBudget.{enabled,minAvailable,maxUnavailable}`, `topologySpreadConstraints`, `resources`, `serviceAccount.{create,name}` | 릴리스 이름 = 서비스 이름이면 fullname/SA 이름도 서비스 이름 |
| ui | `app.endpoints.{catalog,carts,orders,checkout}`, `ingress.{enabled,className,annotations}` | |
| catalog | `app.persistence.{provider: mysql, endpoint, database, secret.{create,name}}` | Secret을 **envFrom**으로 읽음 → 키 이름 `RETAIL_CATALOG_PERSISTENCE_USER/PASSWORD` |
| carts | `app.persistence.{provider: dynamodb, dynamodb.{tableName,createTable}}` | 환경 변수를 추가할 values 키가 없음 (AWS_REGION 주입 불가, 남은 문제 1) |
| orders | `app.persistence.{provider: postgres, endpoint, database, secret}`, `app.messaging.{provider: rabbitmq, rabbitmq.secret}`, `rabbitmq.{create,image.tag,persistentVolume}` | DB Secret 키 `RETAIL_ORDERS_PERSISTENCE_USERNAME/PASSWORD` |
| checkout | `app.persistence.{provider: redis, redis.{endpoint,tls}}`, `app.endpoints.orders` | checkout → orders 호출 주소가 필요 (설계 §3 표에는 없던 값) |

### 내장 RabbitMQ 확인 결과 (ADR-014)
- 키: `rabbitmq.create: true`. 켜면 차트가 `RETAIL_ORDERS_MESSAGING_RABBITMQ_ADDRESSES=orders-rabbitmq:5672`를 직접 채운다 (annotation 불필요)
- 이미지 `public.ecr.aws/docker/library/rabbitmq`: **arm64 지원** 확인
- 영속 볼륨: 기본 `persistentVolume.enabled: false` → **emptyDir**. PV를 켜면 EBS가 AZ에 묶여 노드 교체 때 같은 AZ에만 뜰 수 있어 끈 채로 둔다. 쓰려면 `storageClass: gp3`
- 리소스: StatefulSet 템플릿에 `resources` 자리가 **없다** → requests를 줄 수 없음(BestEffort). 노드 메모리가 부족하면 가장 먼저 쫓겨난다
- 계정: `rabbitmq.secret.username/password`를 비워 두면 차트가 빈 Secret만 만들고 앱은 Spring 기본 `guest/guest`로 접속한다. 공식 이미지는 guest의 원격 접속을 허용하도록 설정돼 있다(ClusterIP로만 노출). Secrets Manager/ESO는 쓰지 않는다

## 📚 배운 것
- **app-of-apps**: 루트 Application 하나가 다른 Application/ApplicationSet 매니페스트를 동기화한다. Terraform은 루트만 만들고 나머지는 Git이 정한다
- **sync-wave와 Application health**: 루트 앱 안에서 wave -2 → -1 → 0 순으로 적용된다. 그런데 ArgoCD 1.8부터 Application 리소스 자체의 health 판정이 빠져 있어서, argocd-cm에 `resource.customizations.health.argoproj.io_Application` Lua를 넣어야 "하위 앱이 Healthy가 될 때까지 기다림"이 된다. ApplicationSet은 health가 없어 기다리지 않는다
- **GitOps Bridge**: cluster secret annotation → ApplicationSet cluster generator → Helm values. server가 `https://kubernetes.default.svc`인 secret을 만들면 ArgoCD 기본 in-cluster를 **대체**한다(같은 클러스터가 둘이 되지 않음). 기본 in-cluster에는 label이 없어서 selector로 고를 수 없기 때문에 이 secret이 필요하다
- **matrix generator**: cluster generator(값) × list generator(서비스 목록). goTemplate에서는 각 문자열 필드를 따로 렌더링하므로 `helm.values` 블록 안에서 `{{- if eq .svc "catalog" }}` 같은 분기가 된다
- **multi-source + `$values`**: 차트는 OCI(upstream), values 파일은 이 레포. `ref: values` source를 두고 `$values/gitops/apps/values/...`로 참조
- **ArgoCD Helm OCI**: `repoURL`에 `oci://`를 붙이지 않는다 (`public.ecr.aws/aws-containers` + `chart:`). public이라 repo secret도 필요 없다
- **directory include glob**: ArgoCD는 구분자 없이 gobwas/glob을 써서 `*`가 `/`까지 매칭한다 (`apps/*.yaml`이 `apps/values/x.yaml`도 잡음). 그래서 루트 앱은 include 대신 **source 2개 + recurse 끔**으로 최상위 파일만 읽게 했다
- **Helm values에서 삭제는 `null`**: 쓰지 않은 키는 차트 기본값이 남는다 → [TS-draft PDB](../troubleshooting/TS-draft-platform-gitops-pdb-min-max-both.md)
- **finalizer와 cascade 삭제**: `resources-finalizer.argocd.argoproj.io`가 있으면 Application을 지울 때 만든 리소스도 지운다. ApplicationSet이 만든 Application에는 ownerReference(blockOwnerDeletion)가 있어서 `kubectl delete --cascade=foreground`가 하위 Application이 다 지워질 때까지 기다린다

## 🧭 설계 결정 (ADR 후보)
1. **루트 앱에는 finalizer를 달지 않는다**. 하위 앱(플랫폼, 서비스)에는 단다. 루트를 지우면 재생성만 멈추고, 삭제 순서는 Makefile이 정한다. 루트에 finalizer가 있으면 LBC와 ui Ingress가 동시에 지워져 ALB가 고아로 남을 수 있다
2. **루트 Application은 `argocd-apps` 차트로 설치**. Application CRD가 argo-cd 릴리스에 들어 있어서 같은 릴리스(`extraObjects`)나 `kubernetes_manifest`(plan 때 CRD 필요)로는 첫 apply가 실패한다. 정의는 `gitops/bootstrap/root-app.yaml` 한 곳에 두고 Terraform이 `yamldecode`해서 넘긴다
3. **ExternalSecret은 서비스 Application 안에 wave -1로**. 서비스 Application이 `gitops/apps/external-secrets`를 include `{{ .svc }}-*.yaml`로 함께 배포한다. Secret이 Ready(ESO 기본 health check)가 된 뒤 Deployment가 만들어져 CreateContainerConfigError가 없다. 네임스페이스와 수명도 서비스와 같다
4. **LBC `enableServiceMutatorWebhook: false`**: type=LoadBalancer Service를 쓰지 않는다. 켜 두면 LBC가 뜨기 전 모든 Service 생성이 webhook(failurePolicy Fail)에 걸린다
5. **CPU requests를 차트 기본보다 낮춤** (ui 100m, catalog 100m, carts 150m, orders 150m, checkout 50m → 합계 1.1 vCPU). 차트 기본(합계 2 vCPU)이면 m6g.medium(1 vCPU)이 섞인 Spot 3대에서 플랫폼까지 올리기 어렵다. 메모리는 JVM이 limit 기준으로 힙을 잡아 기본값 유지
6. **Prometheus PVC retention `whenDeleted: Delete`** + gp3 StorageClass를 kps Application의 두 번째 source로. EKS는 gp3 StorageClass를 주지 않고, StatefulSet을 지워도 PVC는 기본으로 남아 EBS가 고아가 된다
7. **helm/kubernetes provider에 `--profile`을 넣지 않음**: exec가 Makefile의 `AWS_PROFILE`을 물려받는다. aws provider와 같은 자격 증명 경로를 쓰고, 프로필 이름이 다른 사람이나 CI에서도 코드를 고칠 필요가 없다

## 🧹 `make down` 순서안 (Makefile은 메인 담당)
```make
down:
	aws eks update-kubeconfig --name retail-eks --region ap-northeast-2
	# 1) 루트만 지운다 (finalizer 없음 → 하위 앱은 남고 재생성/selfHeal이 멈춘다)
	-kubectl -n argocd delete application root --ignore-not-found --wait=true
	# 2) 서비스 ApplicationSet을 foreground로 → Application 5개 cascade 삭제 → ui Ingress 삭제 → LBC가 ALB 정리
	-kubectl -n argocd delete applicationset retail --ignore-not-found --cascade=foreground --wait=true --timeout=10m
	# 3) Ingress가 남아 있으면 멈춘다 (LBC finalizer가 안 풀림 = ALB가 남아 있을 수 있음)
	@if kubectl get ingress -A -o name 2>/dev/null | grep -q .; then echo "Ingress가 남아 있음. ALB 정리 확인 필요"; exit 1; fi
	# 4) 나머지 플랫폼 (LBC, ClusterSecretStore, ESO, Rollouts, Prometheus)
	-kubectl -n argocd delete applicationsets --all --cascade=foreground --wait=true --timeout=10m
	-kubectl -n argocd delete applications --all --wait=true --timeout=10m
	# 5) 혹시 남은 PVC(EBS) 정리 — ebs-csi(20-eks 애드온)가 살아 있을 때 해야 볼륨이 지워진다
	-kubectl delete pvc --all -n monitoring --wait=true --timeout=5m
	# 6) ALB가 정말 없는지 (LBC는 IngressGroup 이름을 ALB 이름 앞에 붙인다: k8s-retail-...)
	@aws elbv2 describe-load-balancers --region ap-northeast-2 --query "LoadBalancers[?starts_with(LoadBalancerName,'k8s-retail')].LoadBalancerName" --output text
	@for l in $$(echo $(LAYERS) | tr ' ' '\n' | sort -r); do \
		$(MAKE) init-$$l >/dev/null && (cd $(TF_DIR)/$$l && terraform destroy -auto-approve) || exit 1; \
	done
```
- 지금 Makefile의 `kubectl delete applications --all`만으로는 루트가 남아 있어 지운 앱을 다시 만들고, LBC와 Ingress가 동시에 지워질 수 있다
- 이 순서를 건너뛰고 40-platform을 바로 destroy하면: Application finalizer를 풀어 줄 ArgoCD가 먼저 사라져 `argocd` 네임스페이스가 Terminating에 걸린다 (namespace delete timeout 10m 후 실패)

## 🚨 문제와 해결
- [TS-draft PDB에 minAvailable/maxUnavailable이 함께 렌더링됨](../troubleshooting/TS-draft-platform-gitops-pdb-min-max-both.md)

## ⚠️ 남은 문제
1. ~~**carts의 region**~~ → 리뷰 B1로 해결 (아래 "리뷰 반영"). 원래 메모: 차트에 env 추가 키가 없고, 코드(`DynamoDBConfiguration`)는 endpoint가 없으면 SDK 기본 region 체인을 쓴다. Pod Identity는 자격 증명(`AWS_CONTAINER_CREDENTIALS_FULL_URI`)만 넣는다(region은 확인 필요). 남은 경로는 IMDS → **노드의 IMDS hop limit이 2 이상이어야 한다** (infra-core 확인). 안 되면 `configMap.create: false`로 직접 ConfigMap을 만들어 `AWS_REGION`을 넣는 우회가 있다
2. **RabbitMQ(Phase 2 메모)**: StatefulSet replicas 1, emptyDir, requests 없음(BestEffort). 노드 교체/Spot 회수 때 파드가 재시작되고 **큐에 남은 메시지가 사라진다**. replicas 1이라 PDB를 걸면(maxUnavailable 0) drain이 막히고, 차트에 rabbitmq용 PDB 키도 없다. Phase 2 측정 때 주문 이벤트 유실/orders 재연결 시간을 같이 본다. 필요하면 persistentVolume(gp3)을 켜되 AZ 고정을 감수
3. orders가 RabbitMQ보다 먼저 뜨면 연결 실패로 재시작될 수 있다 (같은 Application, 같은 wave). 자연 회복되는지 Wave 2에서 확인
4. 빈 directory source(ui/carts/checkout은 ExternalSecret 파일이 없음)가 ArgoCD에서 에러 없이 빈 source로 처리되는지 Wave 2에서 확인. 문제가 되면 templatePatch로 source를 조건부로 붙인다
5. LBC readiness gate(`elbv2.k8s.aws/pod-readiness-gate-inject` 네임스페이스 label)는 Phase 2(reliability)에서 ui 네임스페이스에 추가 검토
6. ESO 3.x 업그레이드, ApplicationSet health(LBC를 기다리지 않음)는 운영해 보고 판단

## 🔁 리뷰 반영 (reviewer, 같은 날)
| # | 지적 | 반영 |
|---|---|---|
| B1 (차단) | carts가 region을 못 찾는다: Pod Identity는 `AWS_REGION`을 넣지 않고, 노드 IMDS hop limit은 1(유지)이라 파드에서 IMDS 조회가 막힌다. 위 "남은 문제 1"이 실제 문제였다 | carts `configMap: {create: false, name: carts-config}` + 로컬 차트 `gitops/apps/charts/service-extras`가 `carts/carts-config`를 wave -1로 만든다. 키는 차트 `templates/configmap.yaml`의 dynamodb 분기와 같게(`RETAIL_CART_PERSISTENCE_PROVIDER`, `..._DYNAMODB_TABLE_NAME`, `..._DYNAMODB_CREATE_TABLE`) + `AWS_REGION`. `..._DYNAMODB_ENDPOINT`는 넣지 않음(값이 있으면 코드가 `Region.US_WEST_2`로 고정). 모든 서비스 Application에 source로 붙이고 carts일 때만 렌더링 |
| 권장 | RabbitMQ 계정이 빈 값이면 ACCESS_REFUSED 가능 | `app.messaging.rabbitmq.secret.username/password: guest`. 공식 이미지 기본 계정이고 브로커는 ClusterIP라 비밀값이 아님 (주석) |
| 권장 (계약 추가) | ui ALB가 0.0.0.0/0에 열림 | `var.ui_inbound_cidrs`(기본 `[]`) → 비어 있지 않을 때만 annotation `ui_inbound_cidrs`(쉼표 연결). ApplicationSet은 `hasKey`로 확인하고 있을 때만 `alb.ingress.kubernetes.io/inbound-cidrs`를 붙인다. 실제 IP는 `terraform.tfvars`(gitignore), `terraform.tfvars.example`에는 자리표시자 |
| 참고 | tflint 없음 | `terraform/40-platform/.tflint.hcl`(bootstrap 복사), `tflint` 경고 0 |

검증:
```text
$ terraform fmt -check && terraform validate && tflint   # 40-platform
Success! The configuration is valid.   (tflint exit 0)

# ArgoCD goTemplate 흉내: Go text/template + sprig v3.3.0 + missingkey=error 로 helm.values 블록 렌더링
== nocidr ui ->            (빈 값)
== cidr ui -> ingress.annotations.alb.ingress.kubernetes.io/inbound-cidrs: "203.0.113.10/32,198.51.100.0/24"
== missing catalog_db_endpoint -> err=... map has no entry for key "catalog_db_endpoint"

$ helm template (carts)   # 차트 ConfigMap 0개, Deployment envFrom → carts-config, service-extras가 carts-config 1개
$ helm template (orders)  # Secret orders-rabbitmq에 USERNAME/PASSWORD 키 생성
```
- 배운 것: **goTemplate의 `missingkey=error`는 `.a.b` 접근에만 걸린다.** 선택 키는 `hasKey`로 먼저 확인하고 `index`로 읽으면 필수 키의 안전장치를 유지한 채 선택 키를 다룰 수 있다
- 배운 것: 차트가 values로 열어 두지 않은 설정(env 추가)은 **차트가 참조하는 리소스를 대신 만들어 끼워 넣는** 방식으로 우회할 수 있다 (`configMap.create: false` + 같은 이름의 ConfigMap). 대신 차트를 올릴 때 configmap 템플릿의 키가 바뀌었는지 diff를 봐야 한다
- 남은 확인: service-extras도 carts 외 서비스에서는 빈 source가 된다 (남은 문제 4와 같은 종류, Wave 2 확인)

## 💰 리소스 상태와 비용
- AWS 리소스 생성 없음 (코드와 로컬 렌더링만)

## ⏭ 다음 할 일
- [ ] reviewer 리뷰
- [ ] Wave 2: 40-platform apply 후 ArgoCD 접속, `kubectl -n argocd get applications`로 wave 순서대로 Synced/Healthy 확인
- [ ] E2E 후 `make down` 순서안 검증 (ALB, EBS가 남지 않는지)
