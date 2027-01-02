---
title: "02-decision-log"
type: project
status: active
tags:
  - personal-project
  - eks
  - adr
updated: 2026-12-23
---

# Decision Log (ADR)

중요한 기술 결정과 그 이유를 기록한다. 결정이 바뀌면 지우지 말고 상태를 `대체됨`으로 바꾸고 새 ADR을 추가한다.

| # | 제목 | 상태 | 날짜 |
|---|---|---|---|
| ADR-001 | IaC는 Terraform, 레이어 분리 | 채택 | 2026-12-18 |
| ADR-002 | 백엔드는 AWS 관리형, Single-AZ 최소 사양 | 채택 (MQ는 ADR-014 → ADR-015로 대체) | 2026-12-18 |
| ADR-003 | NAT Gateway 1개, Gateway 엔드포인트만 사용 | 채택 | 2026-12-18 |
| ADR-004 | Terraform과 ArgoCD의 경계 | 채택 | 2026-12-18 |
| ADR-005 | 노드는 Graviton Spot Managed Node Group | 채택 | 2026-12-18 |
| ADR-006 | 파드 IAM은 Pod Identity, 네트워크 격리는 노드 SG 단위 | 채택 | 2026-12-18 |
| ADR-007 | 시크릿은 Secrets Manager + External Secrets Operator | 채택 | 2026-12-18 |
| ADR-008 | 인입은 ALB Ingress 1개 공유 | 채택 | 2026-12-18 |
| ADR-009 | CD는 GitHub Actions + ArgoCD + Argo Rollouts | 채택 | 2026-12-18 |
| ADR-010 | 작업을 역할별 서브에이전트로 나누고, apply는 사용자가 직접 | 채택 | 2026-12-19 |
| ADR-011 | Terraform → gitops 값 전달은 ArgoCD cluster secret annotation (GitOps Bridge) | 채택 | 2026-12-19 |
| ADR-012 | 2인 협업 계정 구조: Organizations 멤버 계정 + IAM Identity Center | 채택 | 2026-12-23 |
| ADR-013 | bootstrap state도 S3 state 버킷에 둔다 | 채택 | 2026-12-23 |
| ADR-014 | RabbitMQ는 Amazon MQ 대신 클러스터 안에서 운영 | 대체됨 (ADR-015) | 2026-12-23 |
| ADR-015 | orders 메시징은 Amazon SQS Standard | 채택 | 2026-12-24 |
| ADR-016 | 서비스 차트를 이 레포로 fork (`gitops/charts`) | 채택 | 2026-12-30 |

---

## ADR-001
**IaC는 Terraform, 레이어 분리**
- 배경: 인프라를 자주 만들고 지워야 비용을 아낄 수 있다. 하나의 state에 모두 넣으면 일부만 내리기 어렵고, apply할 때 영향 범위도 커진다.
- 결정: `bootstrap / 10-network / 20-eks / 30-data / 40-platform` 으로 state를 나누고, 값은 `terraform_remote_state`로 전달한다.
- 대안: eksctl(VPC 등 주변 리소스 관리가 약함), CDK(설치되어 있지 않고 학습 비용이 큼), 단일 state(단순하지만 부분 destroy가 어려움).
- 결과: 레이어별로 apply·destroy가 가능하다. 대신 레이어 간 의존 순서를 Makefile로 강제해야 한다.

## ADR-002
**백엔드는 AWS 관리형, Single-AZ 최소 사양**
- 배경: 실무에 가까운 구성을 원한다. 다만 검증 대상은 클러스터와 배포의 무중단이지 DB 장애 조치가 아니다.
- 결정: RDS(`db.t4g.micro`), ElastiCache Valkey(`cache.t4g.micro`), Amazon MQ(`mq.t3.micro`)를 Single-AZ로 둔다. DynamoDB는 On-Demand. upstream의 Aurora와 OpenSearch는 쓰지 않는다.
- 결과: 데이터 계층 비용이 월 약 $80 수준(상시 운영 기준). Multi-AZ는 `var.multi_az`로 켤 수 있다.
- 변경: Amazon MQ 부분은 [ADR-014](#adr-014)(2026-12-23) → [ADR-015](#adr-015) SQS(2026-12-24)로 대체됨. MySQL은 8.0 표준 지원 종료로 8.4 LTS 사용.

## ADR-003
**NAT Gateway 1개, Gateway 엔드포인트만 사용**
- 배경: NAT Gateway는 개당 월 약 $45, Interface 엔드포인트는 엔드포인트마다 AZ별로 시간 요금이 붙는다.
- 결정: NAT 1개(AZ a)와 S3·DynamoDB Gateway 엔드포인트(무료)만 사용한다.
- 결과: AZ a에 장애가 나면 이미지 pull 같은 외부 통신이 불가능하다. 실습 환경이므로 감수한다. 더 줄이려면 fck-nat 인스턴스로 바꿀 수 있다.

## ADR-004
**Terraform과 ArgoCD의 경계**
- 배경: Helm 릴리스를 Terraform으로 관리하면 GitOps와 이중 관리가 되고, 클러스터를 destroy할 때 provider 의존성 문제가 생긴다.
- 결정: Terraform은 AWS 리소스, IAM, Pod Identity 연결, ArgoCD 설치와 루트 Application까지만 맡는다. 클러스터 안의 나머지(LBC, ESO, Rollouts, 모니터링, 앱)는 ArgoCD가 `gitops/`에서 관리한다.
- 결과: 클러스터 안의 상태는 모두 Git에 남는다. ALB처럼 컨트롤러가 만드는 AWS 리소스는 destroy 전에 정리 절차가 필요하다.

## ADR-005
**노드는 Graviton Spot Managed Node Group**
- 배경: 노드는 가장 큰 가변 비용이다. 샘플 앱 이미지는 arm64를 지원한다.
- 결정: AL2023 arm64 AMI, Spot, `t4g.medium / m6g.medium / m7g.medium` 혼합, 3대. Blue/Green 노드 그룹 교체가 가능한 구조로 만든다. Karpenter는 Phase 2 이후에 검토한다.
- 대안: EKS Auto Mode(노드 요금에 관리 수수료가 추가됨), On-Demand(약 3배 비쌈).
- 결과: Spot 회수가 무중단 측정 결과에 섞일 수 있으므로 측정할 때 이벤트를 기록한다.

## ADR-006
**파드 IAM은 Pod Identity, 네트워크 격리는 노드 SG 단위**
- 결정: IRSA 대신 EKS Pod Identity를 쓴다 (OIDC 공급자나 신뢰 정책을 클러스터마다 다시 만들 필요가 없어 재구축이 쉽다). 데이터 SG는 노드 SG에서 오는 트래픽만 허용한다.
- 대안: Security Groups for Pods(t4g 계열은 trunk ENI 지원이 제한되고 구성이 복잡함).
- 결과: 같은 노드의 다른 파드도 DB 포트에 접근할 수 있다. 인증은 DB 계정으로 분리한다. 나중에 NetworkPolicy(VPC CNI)로 보완할 수 있다.

## ADR-007
**시크릿은 Secrets Manager + External Secrets Operator**
- 결정: Terraform이 비밀번호를 만들어 Secrets Manager(`retail/*`)에 저장하고, ESO가 K8s Secret으로 동기화한다. 차트는 `secret.create=false`로 둔다.
- 결과: Git에 비밀번호가 들어가지 않는다. 비용은 시크릿 3개 × $0.40/월. `recovery_window_in_days = 0`으로 바로 다시 만들 수 있게 한다.

## ADR-008
**인입은 ALB Ingress 1개 공유**
- 결정: AWS LBC + IngressGroup으로 ALB 하나를 공유한다. ui만 외부에 노출하고 `target-type: ip`를 쓴다. upstream의 NLB Service 방식은 쓰지 않는다.
- 이유: Argo Rollouts의 ALB 트래픽 라우팅(가중치 카나리)을 쓰기 위해서다. ALB 개수를 늘리지 않아 비용도 늘지 않는다.

## ADR-009
**CD는 GitHub Actions + ArgoCD + Argo Rollouts**
- 결정: fork한 앱 레포의 GHA가 OIDC로 인증해 ECR에 푸시하고 → 이 레포 `gitops/`의 이미지 태그를 갱신하고 → ArgoCD가 동기화하고 → Rollouts가 카나리 분석 후 승격하거나 롤백한다.
- 결과: 상세 설계는 Phase 3 문서에서 작성한다.

## ADR-010
**작업을 역할별 서브에이전트로 나누고, apply는 사용자가 직접**
- 배경: Terraform 레이어 4개와 gitops를 혼자 순서대로 만들면 오래 걸린다. 코드 작성은 레이어별로 독립적이지만 apply는 순서가 있고 비용이 든다. 그리고 이 프로젝트는 포트폴리오이므로 기록과 학습을 빠뜨리면 안 된다.
- 결정: 메인 세션과 7개 에이전트(infra-core, infra-data, platform-gitops, reviewer, reliability, cicd, portfolio-coach)로 나눈다. 레이어 사이 값은 [04-interface-contract](04-interface-contract.md)로 먼저 고정하고, Wave 1은 worktree에서 병렬로 진행한다. 에이전트는 `apply/destroy/push`를 할 수 없고(`.claude/settings.json` deny), apply는 사용자가 직접 실행한다. 규칙은 [05-agent-workflow](05-agent-workflow.md).
- 대안: 한 세션에서 순서대로 진행(단순하지만 느림), 문서 전담 에이전트(기록이 실제 작업과 멀어짐 → 기록은 작업한 에이전트가 쓰고 coach가 다듬는 방식으로 대체).
- 결과: 병렬로 진행할 수 있고, 실수로 리소스를 만들어 비용이 나갈 위험이 없다. 대신 계약을 바꿀 때는 메인이 조율해야 하고, 트러블슈팅 번호는 병합할 때 붙인다.

## ADR-011
**Terraform → gitops 값 전달은 ArgoCD cluster secret annotation (GitOps Bridge)**
- 배경: Amazon MQ 엔드포인트(`b-<uuid>`)와 VPC ID는 재구축할 때마다 바뀐다. 이 값을 `gitops/apps/values/*.yaml`에 직접 적으면 `make down && make up`을 할 때마다 Git을 고쳐야 하고, Phase 1의 "30분 안에 재구축" 기준을 지킬 수 없다.
- 결정: 40-platform이 30-data/20-eks/10-network의 outputs를 읽어 ArgoCD cluster secret의 annotation에 넣는다. ApplicationSet이 cluster generator로 annotation 값을 Helm values에 주입한다. 키 목록은 [04-interface-contract](04-interface-contract.md) §4.
- 대안: Route53 private hosted zone에 고정 CNAME(MQ의 amqps는 TLS 인증서 호스트 이름이 맞지 않아 연결이 실패할 수 있음), 재구축 후 values를 고치는 스크립트(Git 이력이 지저분해지고 수동 단계가 생김).
- 결과: 40-platform이 30-data에도 의존한다(apply 순서는 그대로). AWS EKS Blueprints의 GitOps Bridge와 같은 방식이라 실무 패턴을 익힐 수 있다.

## ADR-012
**2인 협업 계정 구조: Organizations 멤버 계정 + IAM Identity Center**
- 배경: 팀원 1명과 하나의 AWS 환경을 함께 쓴다. root나 액세스 키를 공유하면 누가 무엇을 했는지 구분할 수 없고, 사람이 빠질 때 키를 모두 바꿔야 한다.
- 결정:
  - 관리 계정(snowkwon)은 결제와 조직 관리 전용으로 두고 root만 쓴다(MFA). 리소스는 멤버 계정 `awsproject-dev`에만 만든다.
  - IAM Identity Center(서울, **단일 리전** 조직 인스턴스)에 사람마다 사용자를 만들고, 그룹 `awsproject-admins` → 권한 세트 `AdministratorAccess`(세션 8시간) → `awsproject-dev`에 할당한다. 관리 계정에는 권한을 할당하지 않는다.
  - CLI는 `aws configure sso`로 연결하고, 두 사람 모두 프로필 이름을 `awsproject`로 맞춘다. 영구 액세스 키는 만들지 않는다.
  - 예산 알림은 관리 계정 콘솔에서 만든다(zero-spend, 월 $50, 수신자 2명). 관리 계정 예산은 조직 전체 비용을 합산해서 보므로, bootstrap Terraform에서 Budgets를 만들던 계획은 뺀다.
- 대안: IAM 사용자 + 액세스 키(설정은 빠르지만 영구 키 관리가 필요하고 유출 위험이 큼), 단일 계정에 리소스 직접 생성(관리 계정이 사고 범위에 들어감), 사람마다 계정 분리(비용 2배), Identity Center 다중 리전(2인 실습에 과한 가용성, 추가 설정 필요).
- 변경 (2026-12-24): 팀원 없이 1인으로 진행한다. 구조(그룹 → 권한 세트 → 계정)는 그대로 두고, 쓰지 않는 팀원 사용자와 예산 수신자만 정리한다.
- 결과: CloudTrail에 사람별 이름이 남고 임시 자격 증명만 쓴다. AdministratorAccess는 넓은 권한이라 실무라면 작업별 최소 권한 세트와 Terraform 전용 역할로 나눈다(면접 포인트). 설정 과정의 문제는 [TS-001](troubleshooting/TS-001-free-plan-blocks-identity-center.md).

## ADR-013
**bootstrap state도 S3 state 버킷에 둔다**
- 배경: bootstrap은 state 버킷을 만드는 레이어라 처음에는 local state로 만들 수밖에 없다(닭과 달걀). 그런데 local state는 apply한 사람의 노트북에만 있어서, 분실하면 bootstrap 리소스를 Terraform으로 관리할 수 없고 팀원이 OIDC 권한 같은 것을 고칠 수도 없다.
- 결정: 첫 apply 뒤 `terraform init -migrate-state`로 같은 버킷의 `bootstrap/terraform.tfstate`로 옮긴다. 이후 `make bootstrap`은 다른 레이어와 같은 backend 설정을 쓴다. 새 계정에서 처음 만드는 절차는 `terraform/bootstrap/versions.tf` 주석에 남긴다.
- 대안: local 유지 + 수동 백업(사람에 의존), 분실 시 `terraform import`로 복구(리소스 20개를 하나씩 import해야 함).
- 결과: versioning, 암호화, `use_lockfile`을 다른 레이어와 똑같이 받는다. 버킷이 자기 state를 담는 구조라 버킷을 지우면 안 되며, `prevent_destroy`로 막는다.

## ADR-014
**RabbitMQ는 Amazon MQ 대신 클러스터 안에서 운영** — ⚠ 대체됨: [ADR-015](#adr-015)
- 배경: Wave 1에서 서울 리전 주문 가능 옵션을 조회해 보니(`aws mq describe-broker-instance-options`), RabbitMQ 엔진은 더 이상 `mq.t3.micro`를 지원하지 않고 가장 작은 타입이 `mq.m7g.medium`이었다. 상시 기준 월 ~$25 → ~$123, 작업 시간(월 80h) 기준 +$11로 늘어난다. (원문: worklog `2026-12-23-infra-data-data-layer`, [TS-003](troubleshooting/TS-003-mq-t3-micro-rabbitmq-unavailable.md))
- 결정: orders 차트의 내장 RabbitMQ(`rabbitmq.create: true`)를 클러스터 안 파드로 띄운다. 30-data에서 Amazon MQ, MQ 보안 그룹, `retail/orders-mq` 시크릿, `orders_mq_endpoint` output을 뺀다.
- 대안: A) `mq.m7g.medium`(관리형 유지, 비용 증가), C) in-memory 메시징(비용 0이지만 주문 이벤트 흐름이 빠짐), D) ActiveMQ `mq.t3.micro`(orders 앱이 지원하지 않음).
- 결과: 추가 비용 $0. 대신 RabbitMQ 운영(재시작, 데이터 유실 가능성)을 우리가 책임진다. **Phase 2에서 노드 교체나 Spot 회수로 RabbitMQ 파드가 재시작되면 k6 결과에 섞일 수 있으므로**, 재시작 시점을 기록해 업그레이드 영향과 구분한다. 관리형 vs 자체 운영의 트레이드오프는 면접 포인트로 정리한다.

## ADR-015
**orders 메시징은 Amazon SQS Standard** (ADR-014 대체)
- 배경: Phase 1 재구축 후 메시징을 다시 검토했다. 코드 확인 결과(upstream `src/orders`, 차트 1.6.3):
  - orders는 `in-memory`, `rabbitmq`, **`sqs`** provider를 지원한다 (`SqsMessagingProvider`, Spring Cloud AWS 3.3.0). ADR-014 때는 같은 프로토콜(RabbitMQ) 안에서만 대안을 찾아 이 선택지를 놓쳤다.
  - 주문 이벤트는 `@TransactionalEventListener`에서 **요청 스레드 안에서 동기로** 보낸다 → 브로커 가용성이 곧 주문 API 가용성이다.
  - 클러스터 안 RabbitMQ는 큐가 non-durable(`new Queue(..., false)`)이고 emptyDir, 파드 1개, PDB 없음이라 노드 교체 때 반드시 재시작된다 → **Phase 2 목표(업그레이드 중 5xx 0건)를 직접 위협**하고, 재시작 시 메시지가 사라진다.
- 결정: 30-data에 SQS Standard 큐 `retail-orders-events`(SSE-SQS)를 만들고, 20-eks에 orders Pod Identity 역할(`retail-orders`, `orders/orders`)을 추가한다. 권한은 30-data가 붙인다: 그 큐에 `sqs:SendMessage`, `sqs:GetQueueUrl`만. 차트에 SQS 설정 키가 없어 orders ConfigMap을 service-extras가 만든다(`AWS_REGION`, provider=sqs, 큐 이름, DB 엔드포인트). 차트 내장 RabbitMQ는 끈다.
- 대안:
  - 클러스터 안 RabbitMQ 유지(ADR-014): 비용 $0이지만 위 가용성·내구성 문제
  - Amazon MQ `mq.m7g.medium`: 관리형이지만 상시 월 ~$123 (TS-003)
  - SQS FIFO: 순서·중복 제거를 주지만 **메시지별 지연(`delaySeconds`)을 지원하지 않아** 앱 코드(`delaySeconds(10)`)와 맞지 않는다
  - SNS → SQS 팬아웃: 앱이 SNS를 지원하지 않아 코드 수정이 필요하다
  - SQS Interface VPC 엔드포인트: AZ마다 시간 요금 → 메시지가 작아 NAT 경유를 택한다
- 결과:
  - 비용: 서울 Standard $0.40 / 100만 요청 → 실습 규모에서 사실상 $0
  - 관리형 백엔드 원칙(ADR-002)을 회복하고, Phase 2 측정에서 메시징 장애 요인을 뺀다. 메시지는 SQS에 저장된다(기본 보관 4일)
  - 보안: `guest/guest` 계정 대신 IAM 최소 권한 (orders만 그 큐에 보내기 가능)
  - 대가: 팬아웃이 필요해지면 앱 수정 또는 구조 변경이 필요하다. Standard는 at-least-once·순서 미보장이라 소비자를 붙일 때 멱등 처리를 해야 한다. AWS 전용이며, 로컬 개발은 앱의 `in-memory`를 쓴다
  - 교훈: 인프라 대안을 고르기 전에 **앱이 무엇을 지원하는지**부터 확인한다

## ADR-016
**서비스 차트를 이 레포로 fork (`gitops/charts`)**
- 배경: Phase 2 리허설(1.36 그대로 blue → green)에서 k6 오류 41건이 **모두 파드 종료 1~3초 안에** 났다. upstream 차트 1.6.3은 `preStop`, `terminationGracePeriodSeconds`를 values로 받지 않고, Deployment `maxUnavailable: 1`을 템플릿에 고정했다 ([TS-007](troubleshooting/TS-007-chart-no-prestop.md)).
- 결정: 차트 5개를 원본 그대로 커밋한 뒤, `templates/deployment.yaml`이 `strategy`·`terminationGracePeriodSeconds`·`lifecycle`을 values로 받게만 고친다. **기본값은 upstream 동작과 같게** 두고(렌더링 결과가 OCI 1.6.3과 동일함을 확인), 실제 값은 `gitops/apps/values/common.yaml`(preStop sleep 15초, grace 45초, maxUnavailable 0 / maxSurge 1)에서 준다. ApplicationSet은 public OCI 대신 이 레포 경로를 읽는다.
- 대안:
  - fork한 `retail-store-sample-app` 레포에 두기: 앱 코드와 함께 있지만 ArgoCD 소스가 두 레포가 되고 차트 패키징·배포 단계가 생긴다
  - Kustomize/post-renderer로 upstream 렌더링 결과를 패치: fork는 없지만 ArgoCD 설정이 복잡해지고 패치가 렌더링 결과 구조에 묶인다
  - upstream에 PR: 장기적으로 맞지만 일정을 우리가 정할 수 없다 (별도로 제안 가능)
- 결과: 패치 범위가 `[awsproject patch]` 표시와 커밋 하나로 드러난다. upstream을 올릴 때 원본 덮어쓰기 → 패치 재적용이 필요하다. Phase 3(Argo Rollouts)에서 Deployment를 Rollout으로 바꿀 때도 같은 위치를 고친다.
