---
title: "01-phase1-architecture"
type: project
status: draft
tags:
  - personal-project
  - eks
  - aws
updated: 2026-12-24
---

# Phase 1 설계 — EKS 기반 Retail Store 구축

> 목표: Terraform으로 서울 리전에 EKS와 AWS 관리형 백엔드를 구축하고, retail-store-sample-app을 띄워 주문까지 정상 동작시킨다.
> 관련 문서: [00-roadmap](00-roadmap.md) · [02-decision-log](02-decision-log.md) · [03-cost-guardrails](03-cost-guardrails.md)

## 1. 범위

| 포함 | 제외 (나중 단계 또는 비용 때문에 제외) |
|---|---|
| VPC, EKS, Managed Node Group | 멀티 리전, DR |
| RDS MySQL/PostgreSQL, DynamoDB, ElastiCache, SQS (ADR-015) | OpenSearch(catalog 검색), Bedrock 챗봇(UI chat) |
| ALB Ingress, Pod Identity, External Secrets | 커스텀 도메인, HTTPS (Phase 3 이후 선택) |
| ArgoCD 부트스트랩, Prometheus/Grafana | Security Groups for Pods, 서비스 메시 |

## 2. 전체 구성도

```mermaid
flowchart LR
  user((사용자)) --> alb[ALB<br/>public subnet]
  subgraph VPC["VPC 10.0.0.0/16 · ap-northeast-2 (3 AZ)"]
    alb --> ui
    subgraph EKS["EKS (private subnet, Graviton Spot 노드)"]
      ui[ui] --> catalog & carts & orders & checkout
      checkout --> orders
      argocd[ArgoCD] -.sync.-> ui
      eso[External Secrets]
      prom[Prometheus/Grafana]
    end
    subgraph DATA["database subnet"]
      mysql[(RDS MySQL<br/>catalog)]
      pg[(RDS PostgreSQL<br/>orders)]
      valkey[(ElastiCache Valkey<br/>checkout)]
    end
    catalog --> mysql
    orders --> pg
  orders -->|NAT 경유| sqs[[SQS<br/>retail-orders-events]]
    checkout --> valkey
    nat[NAT GW x1] 
  end
  carts -->|Gateway Endpoint| ddb[(DynamoDB<br/>carts)]
  eso --> sm[Secrets Manager]
  EKS --> nat --> ecr[ECR / 인터넷]
  gh[GitHub] -.-> argocd
```

## 3. 샘플 앱 분석 (upstream 확인 결과)

retail-store-sample-app의 서비스별 Helm 차트(`src/<svc>/chart`)를 그대로 사용하고, values만 이 레포(`gitops/`)에서 관리한다.

| 서비스 | 언어 | `app.persistence.provider` | 백엔드 | 연결 값 |
|---|---|---|---|---|
| ui | Java | — | 다른 서비스 호출 | `app.endpoints.*` = `http://<svc>.<svc>.svc:80` |

> checkout도 orders를 호출한다 (`app.endpoints.orders`).
| catalog | Go | `mysql` | RDS MySQL (8.4) | `endpoint: host:3306`, `secret.username/password` |
| carts | Java | `dynamodb` | DynamoDB | `dynamodb.tableName` (+ IAM 권한) |
| orders | Java | `postgres` / messaging `sqs` | RDS PostgreSQL, Amazon SQS (ADR-015) | `endpoint`, `database`, 큐 이름 `RETAIL_ORDERS_MESSAGING_SQS_TOPIC` (차트에 키 없음 → service-extras ConfigMap) |
| checkout | Node | `redis` | ElastiCache | `redis.endpoint: host:6379` (TLS 사용 안 함) |

확인 사항:
- 이미지가 **multi-arch(amd64/arm64)** 로 배포됨 → Graviton 노드 사용 가능
- 차트 기본값은 `replicaCount: 1`, `podDisruptionBudget.enabled: false` → Phase 1부터 replicas 2와 PDB를 켠다
- 차트에 `secret.create` 옵션이 있음 → `false`로 두고 ESO가 만든 Secret 이름을 지정한다
- `recommendations` 서비스는 아직 구현되지 않음(문서만 있음) → 제외
- 네임스페이스는 upstream 관례대로 **서비스별 네임스페이스**(`catalog`, `carts`, `orders`, `checkout`, `ui`)

## 4. 네트워크

| 구분 | CIDR (AZ a / b / c) | 용도 | 태그 |
|---|---|---|---|
| VPC | 10.0.0.0/16 | | |
| public | 10.0.0.0/24 · 10.0.1.0/24 · 10.0.2.0/24 | ALB, NAT | `kubernetes.io/role/elb=1` |
| private | 10.0.16.0/20 · 10.0.32.0/20 · 10.0.48.0/20 | 노드, 파드 (VPC CNI) | `kubernetes.io/role/internal-elb=1` |
| database | 10.0.3.0/24 · 10.0.4.0/24 · 10.0.5.0/24 | RDS, ElastiCache | DB 서브넷 그룹 |

- **NAT Gateway는 1개**만 둔다(AZ a). 해당 AZ에 장애가 나면 외부 통신이 끊기는 것을 감수한다 → [ADR-003](02-decision-log.md)
- VPC 엔드포인트는 무료인 **Gateway 엔드포인트(S3, DynamoDB)** 만 쓴다. **private ECR**의 이미지 레이어는 S3에서 받으므로 NAT 데이터 비용이 줄어든다. 단 Phase 1에서 쓰는 upstream **public ECR**(`public.ecr.aws`) 이미지와 ECR API 호출은 NAT를 거친다. 실제 효과는 구축 후 NAT `BytesOutToDestination` 지표로 확인한다
- private 서브넷을 /20으로 넉넉히 잡는다 (VPC CNI prefix delegation이 /28 단위로 IP를 할당하기 때문)

## 5. EKS 클러스터

| 항목 | 결정 |
|---|---|
| 버전 | **표준 지원 중인 버전 중 최신에서 한 단계 낮은 버전(N-1)** 으로 시작한다. Phase 2에서 N으로 업그레이드하는 연습을 하기 위해서다. 연장 지원 버전은 사용 금지 (요금 6배). 확인 명령: `aws eks describe-cluster-versions --region ap-northeast-2` |
| 엔드포인트 | public + private. public 접근은 `var.admin_cidrs`(내 IP)로 제한 |
| 인증 | **Access Entries** (`authentication_mode = API`). 클러스터를 만든 사람에게 관리자 권한 부여 |
| 컨트롤 플레인 로그 | 기본은 끔. 필요할 때만 `audit`를 켜고 보존 기간 3일 |
| Terraform 모듈 | `terraform-aws-modules/eks/aws` (구현할 때 최신 메이저 버전으로 고정) |

### EKS 관리형 애드온
| 애드온 | 비고 |
|---|---|
| vpc-cni | `ENABLE_PREFIX_DELEGATION=true` → 작은 인스턴스에서도 파드 수 제한을 늘림 |
| coredns, kube-proxy | 기본 |
| eks-pod-identity-agent | Pod Identity에 필요 |
| aws-ebs-csi-driver | Prometheus PV(gp3)용 |
| metrics-server | HPA, `kubectl top`용 |

애드온 버전은 클러스터 버전에 맞는 기본값으로 둔다. Phase 2 업그레이드에서 애드온도 함께 올린다.

### 노드 그룹
| 항목 | 값 |
|---|---|
| 형태 | Managed Node Group, **Blue/Green 교체가 가능한 구조** (`node_groups` 맵에 `blue`/`green` 키) |
| 아키텍처 | arm64 (Graviton), AL2023 AMI |
| 구매 옵션 | **Spot**, 인스턴스 타입 혼합: `t4g.medium`, `m6g.medium`, `m7g.medium` |
| 크기 | min 3 / desired 3 / max 5 (AZ당 1대) |
| 디스크 | gp3 20GiB |

예상 메모리: Java 서비스 3개 × replicas 2 ≈ 3.6GiB, 플랫폼(ArgoCD, Prometheus, 컨트롤러) ≈ 2.5GiB. 4GiB 노드 3대(할당 가능 약 10GiB)로 충분하다. 부족하면 desired를 4로 올린다.

## 6. 워크로드 배치 기준 (Phase 2 무중단을 미리 대비)

모든 앱 서비스에 공통으로 적용한다.
- `replicaCount: 2`
- `podDisruptionBudget: { enabled: true, maxUnavailable: 1 }` (minAvailable 2와 함께 쓰면 drain이 막히므로 maxUnavailable만 사용)
- `topologySpreadConstraints`: `topology.kubernetes.io/zone`, `maxSkew: 1`, `whenUnsatisfiable: ScheduleAnyway`
- resources requests 지정 (Spot 노드 bin-packing 계산 기준)
- readiness/liveness probe는 차트 기본값을 확인한 뒤 Phase 2에서 보완 (`preStop`, `terminationGracePeriodSeconds`)

## 7. 데이터 계층

| 서비스 | 리소스 | 사양 | 비고 |
|---|---|---|---|
| catalog | RDS MySQL 8.x | `db.t4g.micro`, Single-AZ, gp3 20GiB | Aurora 최소 사양(t4g.medium)보다 저렴 |
| orders | RDS PostgreSQL 16.x | `db.t4g.micro`, Single-AZ, gp3 20GiB | |
| carts | DynamoDB `retail-carts` | On-Demand | PK `id`(S), GSI `idx_global_customerId`(`customerId`) |
| checkout | ElastiCache **Valkey** | `cache.t4g.micro` 노드 1개 | Redis OSS보다 저렴, 프로토콜 호환. TLS 사용 안 함 |
| orders | ~~Amazon MQ~~ → ~~클러스터 안 RabbitMQ (ADR-014)~~ → **Amazon SQS Standard** `retail-orders-events` | SSE-SQS, 기본 보관 4일 | orders 앱의 `sqs` provider. 관리형·비용 $0·Phase 2 측정 보호 → ADR-015 |

공통 설정: `deletion_protection = false`, `skip_final_snapshot = true`, 백업 보존 1일. 자주 만들고 지우는 실습 환경이기 때문이다. `var.multi_az` 변수 하나로 Multi-AZ로 전환할 수 있게 만든다.

## 8. IAM / 보안

### Pod Identity 연결
| 네임스페이스/SA | 역할 | 권한 |
|---|---|---|
| carts/carts | `retail-carts` | DynamoDB `retail-carts` 테이블과 인덱스에 CRUD (`dynamodb:*` 대신 필요한 액션만) |
| orders/orders | `retail-orders` | SQS `retail-orders-events`에 `SendMessage`, `GetQueueUrl`만 (ADR-015) |
| kube-system/aws-load-balancer-controller | `retail-lbc` | AWS 공식 LBC 정책 |
| external-secrets/external-secrets | `retail-eso` | `secretsmanager:GetSecretValue`, `DescribeSecret` (`retail/*` 경로만) |
| kube-system/ebs-csi-controller-sa | `retail-ebs-csi` | `AmazonEBSCSIDriverPolicy` |

> carts 차트는 IRSA 어노테이션(`eks.amazonaws.com/role-arn`)을 쓰도록 되어 있지만, Pod Identity는 어노테이션 없이 연결만 하면 된다. Java AWS SDK v2가 Pod Identity 자격 증명을 지원하는지 구축할 때 확인한다.

### 보안 그룹
| 대상 SG | 인바운드 허용 | 출발지 |
|---|---|---|
| retail-mysql | 3306 | 노드 SG |
| retail-postgres | 5432 | 노드 SG |
| retail-valkey | 6379 | 노드 SG |
| 노드 SG | 앱 포트 | ALB SG (LBC가 자동 관리) |

Security Groups for Pods는 t4g 계열에서 지원이 제한되어 사용하지 않는다. 노드 SG 단위로 허용한다 → [ADR-006](02-decision-log.md)

## 9. 시크릿 흐름

```
Terraform(30-data) ──random_password──▶ Secrets Manager  retail/catalog-db, retail/orders-db
                                              │
                         ExternalSecret (ESO) ▼
                     K8s Secret catalog-db / orders-db ──▶ 차트 secret.create=false, secret.name 지정
```
- Secrets Manager 시크릿은 `recovery_window_in_days = 0`으로 만든다. 그래야 destroy 직후 같은 이름으로 다시 만들 수 있다
- Git에는 시크릿 값을 넣지 않는다. 엔드포인트처럼 민감하지 않은 값만 values에 넣는다

## 10. 인입 (Ingress)

- AWS Load Balancer Controller가 **ALB 1개**를 만든다 (`alb.ingress.kubernetes.io/group.name: retail`)
- 외부에 노출하는 것은 `ui`만 (`target-type: ip`). 나머지 서비스는 ClusterIP
- upstream은 ui를 NLB `Service`로 노출하지만, 여기서는 Phase 3에서 Argo Rollouts의 ALB 가중치 기반 카나리를 쓰기 위해 **ALB Ingress로 바꾼다**
- 처음에는 HTTP와 ALB DNS 주소를 사용한다. 도메인과 ACM 인증서는 선택 사항

## 11. 관측

- **kube-prometheus-stack**: Prometheus 보존 3일, PV 10GiB gp3, Alertmanager 끔
- 앱 메트릭: 차트의 `metrics.enabled`로 ServiceMonitor/annotation 확인 (Phase 3 Rollouts 분석에 사용)
- ALB 메트릭(5xx, 지연 시간)은 CloudWatch 기본 지표로 무료로 확인

## 12. Terraform 레이어와 상태

| 레이어 | 리소스 | 수명 | 의존 |
|---|---|---|---|
| `bootstrap` | tfstate용 S3 버킷, ECR 저장소, GitHub OIDC 공급자와 역할 (Budgets는 관리 계정 콘솔, ADR-012) | **상시 유지** | — |
| `10-network` | VPC, 서브넷, NAT, Gateway 엔드포인트 | 작업할 때만 | — |
| `20-eks` | EKS, 노드 그룹, 애드온, Pod Identity 연결, Access Entries | 작업할 때만 | network |
| `30-data` | RDS ×2, DynamoDB, ElastiCache, Secrets Manager, SG | 작업할 때만 | network, eks(노드 SG) |
| `40-platform` | ArgoCD Helm 설치 + 루트 Application(app-of-apps) + cluster secret(GitOps Bridge) | 작업할 때만 | network, eks, data |

- 상태 파일: `s3://awsproject-tfstate-<account_id>/<layer>/terraform.tfstate`, `use_lockfile = true` (DynamoDB 락 테이블 없음)
- 레이어 사이 값 전달: `terraform_remote_state`. 이름과 형식은 [04-interface-contract](04-interface-contract.md)
- Terraform → gitops 값 전달: ArgoCD cluster secret annotation → [ADR-011](02-decision-log.md)
- **Terraform이 설치하는 것은 ArgoCD까지**다. LBC, ESO, Rollouts, 모니터링, 앱은 모두 ArgoCD가 `gitops/`에서 설치한다. IAM 역할과 Pod Identity 연결은 Terraform이 만든다 → [ADR-004](02-decision-log.md)
- 올리는 순서: `bootstrap`(최초 1회) → 10 → 20 → 30 → 40. 내리는 순서는 반대이고, 40을 destroy하기 전에 ArgoCD 앱을 먼저 지워 ALB와 TargetGroup이 고아 리소스로 남지 않게 한다

## 13. gitops 디렉터리 구성

```
gitops/
├── bootstrap/root-app.yaml        # Terraform이 만드는 app-of-apps 루트
├── platform/                      # sync-wave 순서: -2 → -1 → 0
│   ├── aws-load-balancer-controller.yaml
│   ├── external-secrets.yaml
│   ├── argo-rollouts.yaml
│   └── kube-prometheus-stack.yaml
└── apps/
    ├── retail-appset.yaml         # ApplicationSet: 서비스 5개
    └── values/<svc>.yaml          # 서비스별 values (+ ExternalSecret 매니페스트)
```
차트 출처: 처음엔 upstream 공개 OCI 차트 `oci://public.ecr.aws/aws-containers/retail-store-sample-<svc>-chart`를 사용하고(구축할 때 경로 확인), Phase 3에서 fork 레포의 차트와 이미지로 바꾼다. → **변경 (ADR-016)**: Phase 2에서 이 레포 `gitops/charts/`로 fork했다. 이미지는 아직 upstream.

## 14. 구축 순서와 완료 기준

| # | 작업 | 완료 기준 |
|---|---|---|
| 0 | 계정 구조와 SSO, 도구(kubectl, docker), Budgets 설정 | `aws sts get-caller-identity`가 `awsproject-dev`의 `AWSReservedSSO_AdministratorAccess` 역할 |
| 1 | bootstrap apply | S3 state 버킷과 ECR 생성 |
| 2 | 10-network | 서브넷 9개, NAT 1개 |
| 3 | 20-eks | `kubectl get nodes`에서 arm64 노드 3대 Ready |
| 4 | 30-data | 모든 엔드포인트 output 확인, Secrets Manager에 2개, SQS 큐 1개 (ADR-015) |
| 5 | 40-platform | ArgoCD UI 접속, platform 앱 모두 Healthy |
| 6 | 앱 배포 | 5개 서비스 Healthy, 모든 파드 replicas 2 |
| 7 | **E2E** | ALB 주소로 접속 → 상품 조회 → 장바구니 → 주문 완료. orders DB에 주문 데이터 확인. 주문 후 SQS `ApproximateNumberOfMessages`+`ApproximateNumberOfMessagesDelayed` ≥ 1 (readiness probe는 SQS를 검사하지 않음) |
| 8 | 재현성 | `make down && make up`으로 처음부터 다시 만들어도 30분 안에 7번까지 통과 |

## 15. 리스크와 미결 사항

| 항목 | 대응 |
|---|---|
| Spot 회수로 파드가 재스케줄됨 | replicas 2 + PDB + 인스턴스 타입 다양화. Phase 2 측정 중 회수가 일어나면 기록해 두고 결과를 해석할 때 반영 |
| t4g의 CPU 크레딧 unlimited 과금 | CloudWatch `CPUSurplusCreditsCharged` 확인. 문제가 되면 m 계열만 사용 |
| 차트 OCI 경로와 버전 | 구축할 때 확인하고 버전을 고정 |
| carts의 Pod Identity 지원 여부 | 지원하지 않으면 IRSA로 대체 (OIDC 공급자 추가) |
| bootstrap local state 분실 | state 버킷이 생긴 뒤 bootstrap state도 같은 버킷(`bootstrap/terraform.tfstate`)으로 옮기는 방안을 Wave 1에서 검토. 분실 시 `terraform import`로 복구하는 절차를 런북에 남긴다 |
| `make down` 시 ArgoCD가 앱을 다시 만듦 | 루트 앱이나 ApplicationSet이 남아 있으면 지운 Application이 다시 생겨 ALB가 정리되지 않을 수 있다. platform-gitops가 finalizer와 삭제 순서를 정하고 Makefile에 반영한다 |
| 20-eks를 교체(replace)하면 carts·orders 역할의 인라인 정책(DynamoDB, SQS — 30-data 소유)이 사라짐 | 20-eks를 다시 만든 뒤에는 30-data도 다시 apply한다 |
| carts는 리전을 IMDS에서 찾지 못함 (Pod Identity는 AWS_REGION을 주입하지 않고, 노드 IMDS hop limit 1) | hop limit은 그대로 두고 carts ConfigMap으로 `AWS_REGION` 주입 (Wave 1 리뷰 B1) |
| ~~클러스터 안 RabbitMQ 재시작 (ADR-014)~~ | ADR-015로 SQS 전환해 해소 |
| orders가 주문 요청 안에서 SQS로 동기 전송 | SQS 장애 시 주문 API가 영향받는다. 관리형이라 클러스터 이벤트와는 무관하다. 소비자를 붙일 때는 at-least-once(중복)를 고려한다 |
