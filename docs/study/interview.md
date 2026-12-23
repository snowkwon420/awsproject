---
title: "interview"
type: study
status: draft
tags:
  - study
  - interview
  - eks
updated: 2026-12-19
---

# 면접 예상 질문과 답변 요점

> 지금은 **구현 전**이다. 모든 답은 "설계 의도"로 말하고, 실제 결과는 `<구축 후 기입>` 자리에 채운다. 해 보지 않은 것을 해 본 것처럼 말하지 않는다.
> 각 질문은 **왜 → 대안 → 다시 한다면** 순서로 준비한다. 꼬리 질문까지 대비한다.

## A. 프로젝트 전체

### Q1. 이 프로젝트를 한 문장으로 소개해 주세요.
- Terraform으로 EKS와 관리형 백엔드를 만들고, **클러스터 업그레이드와 앱 배포를 하는 동안 5xx가 0건인지 k6로 측정**하는 프로젝트입니다.
- "띄우는 것"보다 "운영하면서 바꾸는 것"을 검증하는 데 초점을 뒀습니다.
- 꼬리: "왜 그게 중요하죠?" → EKS는 표준 지원이 약 14개월이라 주기적으로 올려야 하고, 연장 지원으로 넘어가면 컨트롤 플레인 요금이 6배가 됩니다.

### Q2. 샘플 앱을 그대로 띄우면 안 되나요?
- upstream 차트를 직접 읽어 보니 `replicaCount: 1`, PDB 꺼짐이 기본이었습니다. 노드 하나만 drain해도 서비스가 끊깁니다.
- 그래서 replicas 2, PDB `maxUnavailable: 1`, AZ topologySpread를 공통 values로 넣었습니다 → [STAR 사례 2](../portfolio/star-stories.md#사례-2-샘플-앱-기본값이-무중단이-아니라는-것을-설계-전에-발견)
- 꼬리: "`minAvailable: 2`는 왜 안 쓰나요?" → replicas가 2면 하나도 내릴 수 없어 drain이 영원히 멈춥니다.

## B. Terraform

### Q3. state를 왜 5개로 나눴나요? 단점은?
- 왜: 비용 때문에 bootstrap만 상시 유지하고 나머지는 작업할 때만 띄웁니다. 레이어별로 올리고 내릴 수 있고, apply 영향 범위가 작습니다.
- 대안: 단일 state(단순하지만 부분 destroy가 어려움), eksctl(VPC 등 주변 리소스 관리가 약함), CDK(학습 비용) → [ADR-001](../02-decision-log.md#adr-001)
- 단점: 의존 순서를 Makefile로 강제해야 하고, 레이어 사이 output 이름이 바뀌면 깨집니다 → 그래서 인터페이스 계약 문서를 먼저 만들었습니다.
- 다시 한다면: 레이어가 더 늘면 Terragrunt 같은 도구로 의존성과 backend 설정을 관리하는 것을 검토하겠습니다 (지금 규모에서는 Makefile로 충분하다고 판단).

### Q4. 레이어 사이에 값은 어떻게 넘기나요? 왜 그 방식이죠?
- `terraform_remote_state`로 상대 레이어의 S3 state에서 outputs를 읽습니다.
- 대안: SSM Parameter Store에 값을 쓰고 읽는 방식(state 읽기 권한을 넓게 주지 않아도 됨), data source로 태그 검색. 이번에는 레이어가 적고 혼자 관리하므로 가장 단순한 remote_state를 골랐습니다.
- 꼬리: "remote_state의 보안 문제는?" → 읽는 쪽이 상대 state 파일 전체를 읽을 권한이 필요합니다. 버킷 접근을 제한하고 민감한 값은 Secrets Manager에 둡니다.

### Q5. state 락은 어떻게 하나요?
- S3 backend의 `use_lockfile = true`로 S3에 락 파일을 둡니다. DynamoDB 락 테이블은 만들지 않았습니다 (Terraform 1.10 이상).
- bootstrap은 state 버킷 자체를 만드는 레이어라 local state를 씁니다 (닭과 달걀).
- 꼬리: "bootstrap local state를 잃어버리면?" → `<확인 필요: 복구 절차를 Phase 0에서 정리>` (import로 다시 가져오는 방법을 생각하고 있으나 해 보지 않았다)

## C. 네트워크와 비용

### Q6. NAT를 1개만 두면 위험하지 않나요?
- 맞습니다. AZ a에 장애가 나면 모든 AZ의 외부 통신이 끊깁니다. 실습 환경이라 월 약 $90을 아끼는 쪽을 택했고, ADR에 감수한 위험으로 적었습니다 → [ADR-003](../02-decision-log.md#adr-003)
- 운영이라면 AZ마다 NAT 1개. 더 줄이려면 fck-nat 같은 NAT 인스턴스를 검토할 수 있습니다.
- S3·DynamoDB는 무료 Gateway 엔드포인트로 NAT를 우회합니다. Interface 엔드포인트는 시간 요금 때문에 쓰지 않았습니다.

### Q7. 비용은 얼마나 드나요? 어떻게 통제하나요?
- 예상: 모두 띄우면 시간당 약 $0.35, 하루 8시간 × 월 10일이면 약 $30. 내린 상태는 $1 미만 → [03-cost-guardrails](../03-cost-guardrails.md)
- 실제: `<구축 후 Cost Explorer 값 기입>`
- 통제: Budgets $50/$100 알림, 작업이 끝나면 `make down`, 연장 지원 버전 금지, AI 에이전트는 apply 불가.
- 꼬리: "`make down`에서 놓치기 쉬운 것은?" → LBC가 만든 ALB는 Terraform state에 없어서, ArgoCD 앱을 먼저 지우지 않으면 고아 리소스로 남습니다.

## D. EKS

### Q8. EKS 버전은 어떻게 골랐나요?
- 표준 지원 중 N-1. Phase 2에서 N으로 올리는 연습을 하기 위해서입니다. `aws eks describe-cluster-versions`로 확인합니다.
- 실제로 고른 버전: `<Phase 0에서 기입>`

### Q9. 업그레이드는 어떤 순서로 할 계획인가요? (Phase 2 설계)
- 사전 점검(Upgrade Insights, 사용 중단 API) → 컨트롤 플레인 → 애드온 → 노드 그룹 Blue/Green 교체.
- Blue/Green: `node_groups` 맵에 `green`을 새 버전으로 추가 → `blue`를 cordon·drain(PDB가 하나씩 내려가게 보장) → `blue` 키 삭제.
- 왜 in-place가 아니라 Blue/Green인가: 문제가 생기면 기존 그룹으로 돌아갈 수 있고, 교체 속도를 내가 통제할 수 있습니다.
- 결과: `<Phase 2 k6 5xx, p95 기입>`

### Q10. Spot 노드로 무중단을 검증하는 게 맞나요?
- 좋은 지적입니다. Spot 회수는 PDB가 막지 못하는 비자발적 중단이라 측정 결과에 섞일 수 있습니다. 그래서 측정 중 Spot 이벤트를 기록하고 해석할 때 반영하기로 했습니다 ([ADR-005](../02-decision-log.md#adr-005)).
- 회수 영향 완화: replicas 2 + AZ 분산 + 인스턴스 타입 3종 혼합.
- 다시 한다면: 측정 구간만 On-Demand 노드 그룹으로 바꿔 변수를 줄이는 방법도 있습니다 (비용과 정확도의 트레이드오프).

### Q11. 왜 Pod Identity인가요? IRSA와 차이는?
- IRSA는 클러스터마다 OIDC 발급자 URL이 바뀌어 재구축할 때마다 IAM 신뢰 정책을 다시 만들어야 합니다. Pod Identity는 신뢰 정책이 `pods.eks.amazonaws.com`으로 고정이고 EKS API의 연결만 다시 만들면 됩니다 → [ADR-006](../02-decision-log.md#adr-006)
- 위험: carts의 Java AWS SDK v2 버전이 Pod Identity를 지원하는지 **확인 필요**. 안 되면 IRSA로 대체합니다.
- 꼬리: "네트워크 격리는?" → Security Groups for Pods 대신 노드 SG 단위로 허용합니다. 같은 노드의 다른 파드도 DB 포트에 닿을 수 있다는 한계를 인정하고, DB 계정으로 인증을 분리했습니다. 나중에 NetworkPolicy로 보완할 수 있습니다.

## E. GitOps

### Q12. AI 에이전트로 만들었다는데, 본인이 한 일은 무엇인가요?
- 설계 결정(ADR 11개)과 인터페이스 계약을 직접 정했고, 에이전트에게는 계약 안에서 코드를 쓰게 했습니다. apply·destroy·push는 권한 설정으로 막고 **제가 직접** 실행합니다 → [ADR-010](../02-decision-log.md#adr-010)
- 리뷰 에이전트의 지적과 제 검토로 고친 것: `<Wave 1 이후 기입>`
- 준비할 것: 레이어 하나를 골라 코드를 줄 단위로 설명할 수 있어야 한다. 이 질문은 반드시 나온다고 생각하고 연습한다.

### Q13. Terraform과 ArgoCD의 경계는 어디인가요?
- AWS API로 만드는 것(IAM, Pod Identity 연결 포함)은 Terraform, 클러스터 안의 쿠버네티스 리소스는 ArgoCD. ArgoCD 자신과 루트 Application만 Terraform이 설치합니다 → [ADR-004](../02-decision-log.md#adr-004)
- 이유: 같은 리소스를 두 도구가 관리하면 서로 덮어씁니다. Helm 릴리스를 Terraform에 두면 destroy 때 provider 의존성 문제도 생깁니다.

### Q14. 재구축하면 엔드포인트가 바뀌는데 Git의 values는 어떻게 하나요?
- GitOps Bridge: Terraform이 ArgoCD cluster secret annotation에 값을 넣고, ApplicationSet cluster generator가 읽어 Helm values로 넣습니다 → [ADR-011](../02-decision-log.md#adr-011), [STAR 사례 1](../portfolio/star-stories.md#사례-1-재구축할-때마다-바뀌는-값을-git에-둘-수-없는-문제)
- 대안과 버린 이유: Route53 CNAME(MQ amqps TLS 호스트 이름 불일치), 수정 스크립트(수동 단계, 지저분한 이력).
- 꼬리: "단점은?" → 값이 Git에 없어서 "지금 실제로 어떤 값이 들어갔는지"를 Git만 보고는 알 수 없습니다. cluster secret을 직접 조회해야 합니다. 40-platform이 30-data에도 의존하게 됩니다.

### Q15. 시크릿은 어떻게 관리하나요?
- Terraform이 `random_password`로 만들어 Secrets Manager(`retail/*`)에 저장 → ESO가 K8s Secret으로 동기화 → 차트는 `secret.create=false`로 그 Secret을 씁니다. Git에는 비밀번호가 없습니다 → [ADR-007](../02-decision-log.md#adr-007)
- 꼬리: "Terraform state에는 비밀번호가 남지 않나요?" → 남습니다. 그래서 state 버킷은 암호화(`encrypt = true`)하고 접근을 제한합니다. `<확인 필요: write-only 속성 등 state에 남기지 않는 방법을 구현 때 검토>`

## F. 배포 (Phase 3 설계)

### Q16. 카나리 배포는 어떻게 자동 롤백하나요?
- Argo Rollouts가 ALB 가중치로 트래픽을 10% → 30% → 60% → 100%로 옮기고, 단계마다 AnalysisTemplate이 Prometheus 에러율과 p95를 확인합니다. 기준을 넘으면 자동 롤백.
- ALB Ingress를 고른 이유가 바로 이 가중치 라우팅입니다 (upstream의 NLB Service에서 변경) → [ADR-008](../02-decision-log.md#adr-008)
- 결과: `<Phase 3 기입>`

### Q17. CI에서 AWS 자격 증명은 어떻게 처리하나요?
- GitHub OIDC: GitHub가 발급한 토큰으로 AWS 역할을 맡아 임시 자격 증명을 받습니다. 저장소에 장기 키가 없습니다. 신뢰 정책의 `sub` 조건으로 특정 레포만 허용합니다 (bootstrap에서 생성 예정).

## G. Phase 0: 계정, 자격 증명, bootstrap (실제로 한 것)

> 2026-12-23 추가. 여기 답은 **실제로 한 일**이다. 자세한 개념은 [Phase 0 학습 가이드](phase0-study-guide.md), 연습은 [Phase 0 퀴즈](phase0-quiz.md).
> Q5의 꼬리 질문 "bootstrap local state를 잃어버리면?"은 아래 Q20으로 답이 생겼다 (ADR-013).

### Q18. 팀원과 AWS 계정을 어떻게 나눠 썼나요?
- Organizations로 관리 계정(결제·조직 전용, root + MFA)과 멤버 계정 `awsproject-dev`(리소스 전용)를 나눴습니다. 사람마다 IAM Identity Center 사용자를 만들고 그룹 → 권한 세트(8시간) → 멤버 계정으로 할당했습니다 → [ADR-012](../02-decision-log.md#adr-012)
- 결과: 영구 액세스 키가 없고, `get-caller-identity`가 `assumed-role/AWSReservedSSO_.../snowkwon`처럼 사람 이름으로 나옵니다.
- 대안: IAM 사용자 + 키(영구 키 유출 위험), 단일 계정(관리 계정이 사고 범위), 사람마다 계정(비용 2배).
- 다시 한다면: AdministratorAccess가 넓습니다. 작업별 최소 권한 세트와 Terraform 전용 역할로 나누겠습니다.
- 꼬리: "Organizations의 Root가 root 사용자인가요?" → 아닙니다. 조직 트리 최상위 폴더 이름입니다.

### Q19. 막혔던 문제 하나를 설명해 주세요. (문제 해결 과정)
- Identity Center가 "Complete your account setup" 페이지만 보여 주며 2일간 열리지 않았습니다 → [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md)
- 가설 9개를 표로 남기며 하나씩 지웠습니다. 무료 플랜 업그레이드 경로를 오래 찾았고, 다른 계정을 관리 계정으로 쓰는 우회도 시도했습니다. 원인은 **계정 등록 절차 미완료**였습니다.
- 교훈: 에러 문장에 원인 후보가 둘(등록 미완료 / 무료 플랜) 있었는데 하나에만 매달렸습니다. 이제는 에러가 주는 후보를 체크리스트로 만들어 먼저 지웁니다.
- 작은 사례 하나 더: `terraform plan`의 `no EC2 IMDS role found`는 EC2 문제가 아니라 자격 증명 탐색 순서의 끝까지 갔다는 뜻이었습니다. 원인은 `AWS_PROFILE`이 없는 터미널이었고, Makefile에 `AWS_PROFILE ?= awsproject`를 둬서 재발을 막았습니다 → [TS-002](../troubleshooting/TS-002-terraform-no-credentials-imds.md)

### Q20. state 버킷 자체의 state는 어디 있나요?
- 같은 버킷의 `bootstrap/terraform.tfstate`입니다. 처음엔 버킷이 없으니 local state로 apply하고, `terraform init -migrate-state`로 옮긴 뒤 `plan`이 `No changes.`인 것으로 검증했습니다 → [ADR-013](../02-decision-log.md#adr-013)
- 왜: local state는 한 사람 노트북에만 있어 2인 협업에 맞지 않고, 잃으면 리소스 20개를 하나씩 import해야 합니다. local 유지 + 백업, import 복구 안과 비교했습니다.
- 위험과 대응: 버킷이 자기 state를 담으니 지우면 안 됩니다 → `prevent_destroy`. 옮길 때 `-reconfigure`를 쓰면 기존 state를 무시해 20개를 새로 만들려 합니다.
- 모르는 것: 옮긴 state의 lineage가 바뀌고 serial이 1부터 시작한 이유는 아직 확인하지 않았습니다. 결과(`No changes`)는 같았습니다.

### Q21. state 버킷은 어떻게 보호했나요?
- versioning(복구), SSE-S3(저장 시 암호화), public access block 4종(공개 실수 차단), `aws:SecureTransport` Deny(전송 중 암호화), BucketOwnerEnforced(ACL 끔), 이전 버전 lifecycle(비용), `prevent_destroy` → `terraform/bootstrap/state_bucket.tf`
- 왜 KMS가 아니라 SSE-S3인가: KMS 키는 월 $1 + 요청 비용이 붙고, 학습 프로젝트에서 키 정책까지 다룰 이점이 적다고 판단했습니다.
- 잠금: `use_lockfile = true`(S3 조건부 쓰기). DynamoDB 락 테이블은 만들지 않았습니다.

### Q22. ECR 태그를 왜 IMMUTABLE로 했나요?
- GitOps는 Git에 적힌 이미지 태그로 배포합니다. 같은 태그를 다른 이미지로 덮어쓸 수 있으면 Git과 실제가 어긋나고 롤백도 믿을 수 없습니다. 대신 `latest`는 쓰지 않고 커밋 SHA 태그를 씁니다 (Phase 3).
- 함께: `scan_on_push`, 최근 10개 유지 lifecycle, `force_delete = false`.

### Q23. GitHub OIDC 신뢰 정책에서 가장 중요한 조건은?
- `sub`입니다. `aud = sts.amazonaws.com`은 모든 GitHub 워크플로 토큰에 같아서, `sub`가 없으면 GitHub의 아무 레포나 역할을 맡습니다.
- `repo:<repo>:*`로 하라는 지시를 받았지만 아무 브랜치나 맡을 수 있어 `ref:refs/heads/main`으로 좁혔고, 변수 validation으로 `*`를 막았습니다. Environment를 쓰면 sub 형식이 `environment:<name>`으로 바뀌는 것도 고려해 변수를 레포 × 컨텍스트 조합으로 만들었습니다.
- 아직 실제 워크플로로 써 보지 않았습니다 (Phase 3). `<Phase 3 결과 기입>`

### Q24. AI 에이전트가 코드를 썼다면 apply는 누가 했나요?
- 제가 직접 했습니다. `plan -out=tfplan`으로 계획을 저장하고 검토한 뒤 `apply tfplan`으로 그대로 적용했습니다(20개 생성). 에이전트는 `apply/destroy/push`가 권한 설정으로 막혀 있습니다 → [ADR-010](../02-decision-log.md#adr-010)
- 첫 plan에서 자격 증명 에러(TS-002)를 직접 만나 해결했고, state 이전도 직접 했습니다.

## 답변 연습 방법
1. 질문 하나당 30초 버전과 2분 버전을 준비한다
2. 숫자는 문서에서 확인한 것만 말한다 ($0.10 → $0.60/h, NAT 월 약 $45, 시간당 약 $0.35)
3. 모르는 꼬리 질문은 "확인해 보지 않았다, 이렇게 확인하겠다"로 답한다
