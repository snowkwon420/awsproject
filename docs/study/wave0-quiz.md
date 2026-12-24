---
title: "wave0-quiz"
type: study
phase: 0
tags:
  - study
  - quiz
  - eks
  - terraform
updated: 2026-12-19
---

# Wave 0 퀴즈

> 범위: 지금까지의 설계 문서와 작업 일지. 먼저 답을 **소리 내어 또는 글로** 말해 본 다음 펼친다. 막히면 링크된 문서를 다시 읽는다.
> 목표: 면접에서 "왜 이렇게 했나요?"에 30초 안에 자기 말로 답하기.

## 문제

### Q1. Terraform 레이어 분리
이 프로젝트는 Terraform state를 `bootstrap / 10-network / 20-eks / 30-data / 40-platform`으로 나눴다. 하나의 state로 두었을 때와 비교해 **얻는 것 두 가지**와 **치르는 대가 한 가지**는?

<details>
<summary>답과 해설</summary>

- 얻는 것: ① 레이어별로 올리고 내릴 수 있다 (bootstrap은 상시 유지, 나머지는 작업할 때만) ② apply 한 번의 영향 범위가 작아서 실수해도 피해가 한 레이어에 머문다. 덤으로 plan이 빨라진다.
- 대가: 레이어 사이 **의존 순서**를 사람이(여기서는 Makefile이) 지켜야 한다. 10 없이 20을 apply하면 `terraform_remote_state`가 읽을 state가 없어 실패한다. 내릴 때는 역순.
- 근거: [ADR-001](../02-decision-log.md#adr-001), [terraform-layers 노트](../concepts/terraform-layers-and-backend.md)
</details>

### Q2. `terraform_remote_state`
20-eks는 10-network가 만든 `private_subnet_ids`를 어떻게 알아내나? 이 방식에서 **"인터페이스 계약" 문서가 필요한 이유**는?

<details>
<summary>답과 해설</summary>

- 20-eks의 `remote_state.tf`에 있는 `data "terraform_remote_state" "network"`가 S3의 `10-network/terraform.tfstate`를 읽고, 그 안의 **outputs**만 꺼내 쓴다 (`data.terraform_remote_state.network.outputs.private_subnet_ids`).
- 쓰는 쪽은 output **이름과 타입**에 의존한다. 10-network가 output 이름을 바꾸면 20-eks가 깨진다. 그래서 이름과 형식을 [04-interface-contract](../04-interface-contract.md)에 먼저 고정하고, 바꿀 때는 메인이 양쪽을 함께 고친다. 팀 개발에서 API 스펙을 먼저 합의하는 것과 같다.
- 주의: remote_state는 상대 레이어의 state **전체를 읽을 권한**이 필요하다. outputs만 노출되지만 state 파일에는 민감한 값이 있을 수 있으므로 버킷 접근을 제한한다.
</details>

### Q3. partial backend configuration
`versions.tf`에 `backend "s3" {}`처럼 **비어 있는** backend 블록이 있다. 왜 여기에 `bucket = "awsproject-tfstate-${var.account_id}"`라고 쓰지 않았나? 값은 어디서 들어오나?

<details>
<summary>답과 해설</summary>

- backend 블록은 `terraform init` 단계에서 읽히는데, 이때는 변수나 data source를 계산하기 전이다. 그래서 **backend 블록 안에는 변수를 쓸 수 없다.**
- 계정 ID가 들어간 버킷 이름을 Git에 고정하고 싶지도 않다(계정 ID는 비밀값 취급).
- 그래서 비워 두고 `init` 때 주입한다: `make backend`가 `backend.hcl.example`에 계정 ID를 넣어 `backend.hcl`(gitignore)을 만들고, Makefile의 `init-%`가 `-backend-config=../backend.hcl -backend-config="key=<layer>/terraform.tfstate"`로 넘긴다.
- 반대로 `remote_state.tf`의 `config` 안에는 `data.aws_caller_identity`를 쓸 수 있다. 이것은 backend가 아니라 일반 data source라서 plan 때 계산되기 때문이다.
</details>

### Q4. NAT Gateway 1개의 트레이드오프
AZ가 3개인데 NAT Gateway를 1개(AZ a)만 둔다. 아낀 것과 잃은 것은? AZ b에 있는 노드가 인터넷으로 나갈 때 추가로 생기는 비용 요소는?

<details>
<summary>답과 해설</summary>

- 아낀 것: NAT는 개당 월 약 $45(+ 데이터 처리 요금). 3개면 약 $135 → 1개로 약 $90 절감.
- 잃은 것: AZ a에 장애가 나면 **모든 AZ**의 private 서브넷이 외부로 나갈 수 없다 (이미지 pull, 외부 API 등). NAT 자체가 단일 장애 지점이 된다.
- 추가 비용 요소: AZ b·c 노드의 트래픽이 AZ a의 NAT로 가므로 **AZ 간 데이터 전송 요금**이 붙는다. 실습 규모에서는 작다.
- 실습 환경이라 감수한다. 운영이라면 AZ마다 NAT 1개가 기본이다. 근거: [ADR-003](../02-decision-log.md#adr-003)
</details>

### Q5. Gateway 엔드포인트
S3와 DynamoDB에 **Gateway 엔드포인트**를 둔다. Interface 엔드포인트와 무엇이 다른가? ECR 이미지를 받을 때 이 엔드포인트가 도움이 되는 이유는? 그리고 **도움이 안 되는 부분**은?

<details>
<summary>답과 해설</summary>

- Gateway 형: 라우트 테이블에 "S3/DynamoDB 행 트래픽은 이 엔드포인트로"라는 경로를 추가하는 방식. **무료**이고 S3, DynamoDB 두 서비스만 있다.
- Interface 형: 서브넷에 ENI(사설 IP)를 만들어 그 IP로 접근하는 방식(PrivateLink). 엔드포인트마다, AZ마다 시간 요금 + 데이터 요금이 붙는다.
- ECR(private)의 이미지 **레이어**는 실제로 S3에 저장되어 있어서, 레이어 다운로드가 Gateway 엔드포인트로 가고 NAT 데이터 처리 요금이 줄어든다.
- 도움이 안 되는 부분: ECR **API 호출**(`ecr.api`, `ecr.dkr`, 인증 토큰, manifest)은 여전히 NAT를 탄다. 그리고 Phase 1에서 쓰는 upstream 공개 이미지(public ECR)는 내 리전 S3가 아니라서 이 혜택이 없을 가능성이 크다 → **확인 필요** (구축 후 NAT 데이터 처리량으로 확인).
</details>

### Q6. EKS 버전 N-1과 연장 지원 요금
왜 최신 버전이 아니라 **표준 지원 중 N-1**로 시작하나? 연장 지원 버전을 금지한 이유를 숫자로 말해 보라.

<details>
<summary>답과 해설</summary>

- N-1로 시작하는 이유: Phase 2의 목표가 "업그레이드하면서 무중단"이다. 처음부터 최신이면 올릴 버전이 없다. N-1이면 N으로 올리는 연습을 할 수 있고, N-1도 표준 지원 중이라 추가 요금이 없다.
- 연장 지원: 표준 지원(약 14개월)이 끝난 버전은 연장 지원(약 12개월)으로 넘어가고, 컨트롤 플레인 요금이 **시간당 $0.10 → $0.60 (6배)**, 월로 약 $73 → 약 $438이 된다.
- 확인 명령: `aws eks describe-cluster-versions --region ap-northeast-2` (아래 실습 2)
- 근거: [01-phase1-architecture](../01-phase1-architecture.md) §5, [03-cost-guardrails](../03-cost-guardrails.md), [eks-version-lifecycle 노트](../concepts/eks-version-lifecycle.md)
</details>

### Q7. Pod Identity와 IRSA
carts 파드가 DynamoDB에 접근하려면 AWS 권한이 필요하다. IRSA 대신 Pod Identity를 고른 이유를 **"재구축"** 관점에서 설명하라. 설계 문서가 남긴 **확인 필요 항목**은?

<details>
<summary>답과 해설</summary>

- IRSA: 클러스터마다 고유한 OIDC 발급자(issuer) URL이 생긴다. IAM에 OIDC 공급자를 등록하고, 역할의 신뢰 정책에 그 URL과 `system:serviceaccount:<ns>:<sa>`를 적는다. 클러스터를 지우고 다시 만들면 **URL이 바뀌어** 신뢰 정책을 다시 만들어야 한다. ServiceAccount에도 역할 ARN annotation을 달아야 한다.
- Pod Identity: 신뢰 정책은 `pods.eks.amazonaws.com` 서비스 하나만 믿으면 되고, "클러스터 + 네임스페이스 + SA ↔ 역할"을 EKS API의 **연결(association)** 로 만든다. 노드의 `eks-pod-identity-agent`가 자격 증명을 건네준다. 클러스터가 바뀌어도 역할은 그대로 쓰고 연결만 다시 만든다.
- 확인 필요: carts는 Java AWS SDK v2를 쓰는데, 그 SDK 버전이 Pod Identity 자격 증명(컨테이너 자격 증명 공급자)을 지원하는지 구축 때 확인한다. 안 되면 IRSA로 대체한다 ([01-phase1-architecture](../01-phase1-architecture.md) §8, §15).
- 근거: [ADR-006](../02-decision-log.md#adr-006), [pod-identity-vs-irsa 노트](../concepts/pod-identity-vs-irsa.md)
</details>

### Q8. Spot과 PDB
노드가 Spot이다. PDB `maxUnavailable: 1`을 걸어 두면 **Spot 회수 때도** 파드가 한 번에 하나씩만 내려가는가?

<details>
<summary>답과 해설</summary>

- **아니다.** PDB는 Eviction API를 통한 **자발적 중단**(drain, 노드 그룹 교체, 업그레이드)에만 적용된다. Spot 회수는 2분 예고 후 AWS가 인스턴스를 가져가는 **비자발적 중단**이라, 시간이 지나면 PDB와 상관없이 노드가 사라진다.
- 그래서 Spot에 대한 방어는 PDB가 아니라 ① replicas 2 + **topologySpread**로 같은 노드·AZ에 몰리지 않게 하고 ② 인스턴스 타입을 섞어(`t4g/m6g/m7g.medium`) 한꺼번에 회수될 확률을 낮추는 것이다. Managed Node Group은 Spot 회수 예고·재조정 신호를 받으면 노드를 drain하려고 시도하는데, 이때는 PDB가 적용된다(시간 안에 끝나면).
- 함정: replicas 2에 `minAvailable: 2`를 쓰면 drain이 영원히 멈춘다 → `maxUnavailable: 1`만 쓴다.
- Phase 2 측정 중 Spot 회수가 섞이면 결과 해석이 달라지므로 이벤트를 기록한다 ([ADR-005](../02-decision-log.md#adr-005)).
</details>

### Q9. GitOps와 Terraform의 경계
AWS Load Balancer Controller를 Terraform `helm_release`로 설치하지 않고 ArgoCD로 설치한다. 그런데 LBC의 **IAM 역할과 Pod Identity 연결**은 Terraform이 만든다. 경계를 어떻게 그었는지 한 문장으로 말하라. 이 경계 때문에 생기는 **destroy 시 주의점**은?

<details>
<summary>답과 해설</summary>

- 경계: **AWS API로 만드는 것(IAM, Pod Identity 연결 포함)은 Terraform, 클러스터 안의 쿠버네티스 리소스는 ArgoCD.** 예외는 ArgoCD 자신과 루트 Application, cluster secret(닭과 달걀 문제 때문에 Terraform이 설치).
- 이유: 같은 리소스를 두 도구가 관리하면 서로 덮어쓴다. Helm 릴리스를 Terraform에 두면 클러스터를 destroy할 때 helm/kubernetes provider가 이미 사라진 클러스터에 접속하려다 실패하는 문제도 있다.
- destroy 주의점: ALB와 TargetGroup은 LBC가 **AWS에 직접** 만든 것이라 Terraform state에 없다. 클러스터를 먼저 지우면 ALB가 고아로 남아 요금이 계속 나간다. 그래서 `make down`은 ArgoCD 앱을 먼저 지워 LBC가 ALB를 정리하게 한 뒤 40 → 10 순서로 destroy한다.
- 근거: [ADR-004](../02-decision-log.md#adr-004), [03-cost-guardrails](../03-cost-guardrails.md) §4
</details>

### Q10. GitOps Bridge (ADR-014/015 이전 설계 기준 문제. 지금은 MQ 대신 SQS 큐 이름 `orders_queue_name`이 같은 경로로 간다)
Amazon MQ 엔드포인트는 재구축 때마다 바뀐다. 이 값이 orders 차트의 `rabbitmq.addresses`까지 가는 경로를 순서대로 말하라.

<details>
<summary>답과 해설</summary>

1. 30-data가 MQ를 만들고 output `orders_mq_endpoint` (`amqps://host:5671`)를 낸다
2. 40-platform이 `terraform_remote_state "data"`로 그 값을 읽는다
3. 40-platform이 `argocd` 네임스페이스의 cluster secret에 annotation `orders_mq_endpoint`로 넣는다
4. gitops의 ApplicationSet이 **cluster generator**로 이 secret을 찾아(label `environment: dev`) annotation을 템플릿 변수로 받는다
5. 생성된 orders Application의 Helm values에 `{{metadata.annotations.orders_mq_endpoint}}`로 들어간다
- Git에는 "어디서 값을 가져올지"만 있고, 값 자체는 없다. 대안(Route53 CNAME, 수정 스크립트)을 버린 이유는 [STAR 사례 1](../portfolio/star-stories.md#사례-1-재구축할-때마다-바뀌는-값을-git에-둘-수-없는-문제).
- 근거: [ADR-011](../02-decision-log.md#adr-011), [gitops-bridge 노트](../concepts/gitops-bridge.md)
</details>

### Q11. git worktree
Wave 1에서 세 에이전트가 동시에 코드를 쓴다. 같은 폴더에서 브랜치만 바꿔 가며 하면 왜 안 되나? worktree를 쓰기 전에 첫 커밋을 먼저 한 이유는?

<details>
<summary>답과 해설</summary>

- 한 폴더에는 한 번에 한 브랜치만 체크아웃된다. 세 에이전트가 같은 폴더에서 동시에 일하면 서로의 파일 변경이 섞이고, 한쪽이 브랜치를 바꾸면 다른 쪽 작업 파일이 바뀌어 버린다.
- worktree는 같은 저장소(같은 `.git` 객체)를 공유하면서 브랜치마다 **다른 폴더**를 체크아웃한다. 저장소를 여러 번 clone하는 것보다 가볍고, 병합도 같은 저장소 안에서 한다.
- 첫 커밋: worktree는 기존 커밋을 기준으로 새 브랜치를 만든다. 커밋이 하나도 없으면 기준점이 없다 ([에이전트 준비 일지](../worklog/2026-12-19-agent-setup.md)).
- 이 프로젝트에서는 트러블슈팅 번호 충돌도 같은 이유로 생길 수 있어 `TS-draft-<agent>-...` 규칙을 만들었다.
</details>

### Q12. 보너스: 서브에이전트와 안전장치
에이전트가 `terraform apply`를 못 하게 막은 이유를 두 가지 말하라. 에이전트에게 허용된 Terraform 명령은?

<details>
<summary>답과 해설</summary>

- 이유: ① **비용**: apply는 돈이 드는 리소스를 만든다. 실수로 띄우고 잊으면 요금이 계속 나간다 ② **학습**: 사용자가 직접 apply하면서 출력과 순서를 이해해야 포트폴리오에서 설명할 수 있다.
- 허용: `terraform fmt`, `terraform init -backend=false`, `terraform validate`. `terraform plan`은 bootstrap apply 이후(state 버킷이 있어야)만 가능.
- 근거: [ADR-010](../02-decision-log.md#adr-010), [05-agent-workflow](../05-agent-workflow.md) §3, `.claude/settings.json`
</details>

---

## 직접 해볼 실습 (AWS 리소스를 만들지 않음)

### 실습 1. 레이어 정적 검증과 partial backend 이해
```bash
cd terraform/20-eks
terraform init -backend=false     # backend 없이 provider만 받는다 (S3에 접속하지 않음)
terraform validate                # 문법과 타입 검사
terraform fmt -check -recursive ..  # 형식 검사 (고치지 않고 확인만)
```
- 관찰할 것: `-backend=false` 없이 `terraform init`을 하면 무엇을 물어보거나 어떤 에러가 나는가? (bucket이 비어 있어서) → Q3과 연결해 설명해 보기
- 해 볼 것: `Makefile`의 `init-%` 규칙을 읽고, `make init-20-eks`가 실제로 어떤 `terraform init` 명령이 되는지 손으로 적어 본다 (실행하지 않아도 됨. `make -n init-20-eks`로 확인 가능 — `-n`은 명령을 출력만 하고 실행하지 않는다)

### 실습 2. EKS 버전 고르기 (읽기 전용, 자격 증명 필요)
```bash
aws eks describe-cluster-versions --region ap-northeast-2 \
  --query 'clusterVersions[].[clusterVersion,status,endOfStandardSupportDate,endOfExtendedSupportDate]' \
  --output table
```
- 조회만 하므로 요금이 없다. Phase 0에서 자격 증명을 설정한 뒤 해 본다
- 해 볼 것: 출력에서 표준 지원 중인 최신 버전 N과 N-1을 찾아 `terraform/20-eks/terraform.tfvars.example`의 `cluster_version`에 무엇을 넣을지 정하고, N-1의 표준 지원 종료일이 프로젝트 기간보다 뒤인지 확인한다
- 결과를 [증빙 체크리스트](../portfolio/evidence-checklist.md)의 `phase0/eks-versions.txt`로 저장한다

### 실습 3. git worktree 체험 (로컬만)
```bash
git worktree add ../awsproject-try -b try/worktree   # 옆 폴더에 새 브랜치 체크아웃
git worktree list                                    # 폴더 2개, 브랜치 2개 확인
cd ../awsproject-try && git status && cd -
git worktree remove ../awsproject-try                # 정리
git branch -d try/worktree
```
- 관찰할 것: 두 폴더에서 `git log`가 같은 이력을 보여 주는가? 한쪽에서 커밋하면 다른 쪽에서 `git log try/worktree`로 보이는가?
- 이미 체크아웃된 `main`을 다른 worktree에서 또 체크아웃하려고 하면 어떤 에러가 나는가? (`git worktree add ../x main`) → 에러 원문을 작업 일지에 남겨 본다
