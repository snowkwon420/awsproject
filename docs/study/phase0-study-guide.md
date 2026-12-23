---
title: "phase0-study-guide"
type: study
phase: 0
tags:
  - study
  - aws-account
  - aws-credentials
  - terraform
  - github-oidc
updated: 2026-12-23
---

# Phase 0 학습 가이드: 계정, 자격 증명, state, bootstrap

> 범위: Wave 0 ~ Phase 0에서 **실제로 한 것만** 다룬다 (2026-12-18 ~ 12-23).
> 읽는 법: 주제마다 **한 줄 요약 → 왜 필요한가 → 우리 프로젝트에서 어디에 있나 → 흔한 오해** 순서다. 다 읽은 뒤 [Phase 0 퀴즈](phase0-quiz.md)를 푼다.
> 이미 정리된 내용은 다시 쓰지 않고 링크만 건다: [terraform-layers-and-backend](../concepts/terraform-layers-and-backend.md), [git-worktree-and-subagents](../concepts/git-worktree-and-subagents.md), [eks-version-lifecycle](../concepts/eks-version-lifecycle.md), [workflow-overview](../concepts/workflow-overview.md)
> 더 깊게: [aws-account-structure](../concepts/aws-account-structure.md), [aws-credentials-chain](../concepts/aws-credentials-chain.md), [github-oidc](../concepts/github-oidc.md)

## 목차
1. [AWS 계정 구조](#1-aws-계정-구조)
2. [자격 증명](#2-자격-증명)
3. [Terraform state](#3-terraform-state)
4. [bootstrap 리소스](#4-bootstrap-리소스)
5. [GitHub OIDC](#5-github-oidc)
6. [협업 장치](#6-협업-장치)
7. [비용](#7-비용)

---

## 1. AWS 계정 구조

### 한 줄 요약
**AWS 계정은 건물, IAM 사용자는 그 건물 하나의 열쇠, Identity Center 사용자는 여러 건물에 들어가는 사원증이다.** 우리는 결제용 건물(관리 계정)과 작업용 건물(멤버 계정)을 나누고, 사람마다 사원증을 만들었다.

### 왜 필요한가
- 2명이 한 환경을 쓴다. root 비밀번호나 액세스 키를 공유하면 **누가 무엇을 했는지 구분할 수 없고**, 한 사람이 빠질 때 키를 전부 바꿔야 한다 ([ADR-012](../02-decision-log.md#adr-012)).
- 관리 계정에 리소스를 만들면, 사고가 났을 때 결제와 조직 관리까지 위험해진다. 그래서 리소스는 멤버 계정에만 만든다.

### 핵심

```text
AWS Organizations (조직)
└── Root  ← 조직 트리의 맨 위 "폴더" 이름. root 사용자와 상관없음
    ├── 관리 계정 snowkwon        결제 + 조직 관리 전용, root 로그인만 (MFA)
    │                             예산 알림도 여기서 (조직 전체 합산)
    └── 멤버 계정 awsproject-dev   실제 리소스(S3, ECR, 나중에 EKS)는 여기에만
              ▲
              │ 권한 세트를 "할당"하면 이 계정 안에
              │ IAM 역할 AWSReservedSSO_AdministratorAccess_xxxx 가 자동으로 생긴다
              │
IAM Identity Center (서울 리전, 조직 인스턴스)
  사용자(나, 팀원) → 그룹 awsproject-admins → 권한 세트 AdministratorAccess(8시간)
```

| 용어 | 쉬운 뜻 |
|---|---|
| **AWS 계정** | 리소스와 요금을 담는 단위. 이메일 하나에 계정 하나 |
| **root 사용자** | 계정을 만든 이메일로 로그인하는 사용자. 모든 권한. 일상 작업에 쓰지 않는다 |
| **IAM 사용자** | 한 계정 안에서만 통하는 사용자. 영구 액세스 키를 가질 수 있다 |
| **Organizations** | 여러 계정을 묶어 결제를 합치고 관리하는 서비스 |
| **관리 계정 / 멤버 계정** | 조직을 만든 계정 / 조직에 속한 나머지 계정 |
| **OU (조직 단위)** | 계정을 묶는 폴더. 지금은 만들지 않고 Root 바로 아래에 계정을 뒀다 |
| **Identity Center 사용자** | 조직 전체에 통하는 사람 계정. 여러 계정에 로그인할 수 있다 |
| **권한 세트 (permission set)** | "이 계정에 들어가면 이런 권한"이라는 템플릿 |
| **글로벌 서비스 / 리전 서비스** | 리전이 "글로벌"로 고정되는 서비스(IAM, Organizations, Billing) / 리전마다 따로인 서비스(Identity Center, S3 버킷, ECR, EKS) |

- **로그인 = 역할 맡기**: 포털에서 `awsproject-dev`를 고르면, 그 계정의 `AWSReservedSSO_*` 역할을 임시로 맡는다. 그래서 확인 결과가 `user/...`가 아니라 `assumed-role/...`이다.

### 우리 프로젝트에서 어디에 있나
- 결정: [ADR-012](../02-decision-log.md#adr-012), 과정: [2026-12-23 계정 설정 일지](../worklog/2026-12-23-aws-account-setup.md)
- 확인 명령과 결과:
  ```text
  $ aws sts get-caller-identity --query Arn --output text
  arn:aws:sts::<ACCOUNT_ID>:assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/snowkwon
  ```
  - `sts` + `assumed-role`: 임시로 역할을 맡은 상태
  - `AWSReservedSSO_AdministratorAccess_xxxx`: 권한 세트 이름에서 자동으로 만들어진 역할
  - 마지막 `snowkwon`: 세션 이름 = Identity Center 사용자 이름. CloudTrail에 사람별로 남는 이유
- 막혔던 곳: [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md). 계정 **등록 절차가 끝나지 않아서** Identity Center와 CloudShell이 열리지 않았다 (2일, 가설 9개).

### 흔한 오해
- **"Organizations 화면의 Root = root 사용자"** → 아니다. 조직 트리 최상위 폴더 이름이다.
- **"팀원의 AWS 계정을 조직에 초대하면 같이 쓸 수 있다"** → 아니다. 그러면 팀원 계정의 **요금만** 내가 내게 된다. 우리 환경에 들어오게 하려면 Identity Center **사용자**를 만든다.
- **"화면에 계정 2개가 보이니 조직에 계정이 2개다"** → 실제로는 콘솔 **멀티 세션** 화면이었다 (내가 착각했던 것, TS-001 가설 3).
- **"AdministratorAccess면 됐다"** → 2인 실습이라 넓게 줬을 뿐이다. 실무라면 작업별 최소 권한 세트와 Terraform 전용 역할로 나눈다 (ADR-012 결과).

---

## 2. 자격 증명

### 한 줄 요약
**자격 증명은 "AWS API를 부를 때 내미는 신분증"이다. AWS 도구는 정해진 순서대로 신분증을 찾고, 끝까지 못 찾으면 마지막으로 "혹시 EC2인가?" 하고 IMDS에 물어본다.**

### 왜 필요한가
- Terraform도 AWS CLI도 결국 AWS API를 부른다. API 요청마다 서명이 필요하고, 서명에는 자격 증명(키)이 필요하다.
- 우리는 **영구 액세스 키를 만들지 않았다**. SSO로 로그인해서 받은 임시 자격 증명만 쓴다. 유출돼도 시간이 지나면 쓸모없어진다.

### 핵심

```text
aws configure sso  (1번만)  → ~/.aws/config 에 [profile awsproject] 생성
aws sso login      (매일)   → 브라우저 로그인 + MFA → SSO 토큰을 ~/.aws/sso/cache 에 저장
terraform / aws    (작업)   → 프로필 awsproject → 토큰으로 역할의 임시 키를 받아 사용
```

**자격 증명 탐색 순서 (간단히)**. 정확한 순서는 SDK마다 조금씩 다르다. 큰 흐름만 기억한다.
```text
1. 환경 변수        AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN
2. 프로필           AWS_PROFILE 로 고른 프로필 (없으면 "default" 프로필)
                    → SSO 설정, assume role, ~/.aws/credentials 의 키 등
3. 웹 ID 토큰, 컨테이너 자격 증명 (EKS IRSA, Pod Identity, ECS 등)
4. EC2 IMDS         "내가 EC2라면 인스턴스 역할을 주세요" (169.254.169.254)
```
- 노트북은 EC2가 아니다. 4번까지 내려오면 IMDS 요청이 시간 초과로 실패하고, 에러 메시지에 `EC2 IMDS`가 찍힌다.

### 우리 프로젝트에서 어디에 있나
- [TS-002](../troubleshooting/TS-002-terraform-no-credentials-imds.md): `~/.zshrc`를 고치기 **전에** 연 터미널이라 `AWS_PROFILE`이 비어 있었다. 우리 `~/.aws/config`에는 `awsproject` 프로필만 있으니 `default`도 없다 → 4번 IMDS까지 내려가서 실패.
  ```text
  Error: failed to refresh cached credentials, no EC2 IMDS role found, operation error ec2imds: GetMetadata, request canceled, context deadline exceeded
  ```
- 재발 방지: `Makefile` 첫 줄 근처 `export AWS_PROFILE ?= awsproject`. `?=`는 "이미 값이 있으면 그대로, 없으면 이 값"이다. 그래서 `make`로 실행하면 안전하고, `terraform`을 직접 칠 때는 직접 확인해야 한다.
- 세션 길이: 권한 세트 세션 8시간 ([ADR-012](../02-decision-log.md#adr-012)). 지나면 `aws sso login`을 다시 한다.

### 흔한 오해
- **"IMDS 에러가 났으니 EC2 설정 문제다"** → 아니다. "자격 증명을 **끝까지 못 찾았다**"는 신호다 (TS-002 배운 점).
- **"Terraform이 AWS CLI를 호출한다"** → 아니다. 둘 다 AWS API를 직접 부르고 `~/.aws`의 설정만 공유한다 ([phase1-concepts](../concepts/phase1-concepts.md) §8).
- **"`aws sso login`을 했으니 어느 터미널이든 된다"** → 토큰은 공유되지만, **어느 프로필을 쓸지**는 터미널마다 환경 변수로 정해진다. 둘은 별개다.
- **"`aws configure`로 키를 넣는 게 더 간단하다"** → 간단하지만 키가 평문으로 디스크에 남고, 만료되지 않는다. 우리는 일부러 쓰지 않았다.

---

## 3. Terraform state

### 한 줄 요약
**state는 "Terraform이 만든 것의 장부"다. 장부가 사라지거나 두 사람이 동시에 고치면 안 되므로 S3에 두고(버전 관리·암호화) 잠금을 건다.**

### 왜 필요한가
- Terraform은 `코드(원하는 모습)`와 `state(내가 만든 것 기록)`와 `실제 AWS`를 비교해서 무엇을 바꿀지 계산한다. state가 없으면 이미 있는 리소스를 "없다"고 보고 새로 만들려 한다.
- state에는 계정 ID, 나중에는 DB 비밀번호 같은 민감한 값이 **평문**으로 들어간다. 그래서 Git에 넣지 않는다 (`.gitignore`의 `*.tfstate`).

### 핵심

**1) 닭과 달걀: bootstrap**
```text
state 버킷이 있어야 state를 S3에 둔다  ↔  state 버킷도 Terraform으로 만든다

해결 (ADR-013):
 ① backend 블록을 잠시 끄고 local state로 첫 apply   → 버킷 생성 (20개 리소스)
 ② backend "s3" {} 를 살리고 terraform init -migrate-state
      → local 장부를 S3 bootstrap/terraform.tfstate 로 "복사"
 ③ terraform plan 이 "No changes." 인지 확인         → 장부와 실제가 일치
 ④ local terraform.tfstate 삭제 (백업은 ~/bootstrap-tfstate-backup.json)
```

**2) `-migrate-state` vs `-reconfigure`**
| 옵션 | 기존 state를 | 언제 |
|---|---|---|
| `-migrate-state` | 새 backend로 **복사**한다 | backend를 옮길 때 (local → S3) |
| `-reconfigure` | **무시**하고 새 backend 설정으로 시작한다 | 이미 S3에 state가 있고, 설정만 다시 잡을 때 (Makefile `init-%`) |

- 옮길 때 `-reconfigure`를 썼다면: S3의 새 key는 비어 있으므로 Terraform은 "리소스 0개"로 보고 20개를 새로 만들려 한다. 이름이 겹쳐서 apply가 실패하거나, 이름이 안 겹치는 리소스는 중복으로 생긴다.
- Makefile의 `init-%`가 `-reconfigure`를 써도 괜찮은 이유: 이전이 **이미 끝나서** state가 S3에 있기 때문이다. 레이어를 오가며 init할 때 이전 설정이 꼬이지 않게 하려는 용도다.

**3) `plan -out` → `apply tfplan`**
```bash
terraform plan -out=tfplan   # 계획을 파일로 저장
#   ... 사람이 읽고 검토 ...
terraform apply tfplan       # 저장된 계획 "그대로만" 적용. 확인 질문 없음
```
- 검토한 내용과 적용하는 내용이 같다는 보장이 생긴다. 그 사이에 코드나 실제 상태가 바뀌면 apply가 거부된다 (확인 필요: 정확한 거부 조건은 Terraform 문서로 재확인).
- plan 파일에도 민감한 값이 들어갈 수 있어서 `.gitignore`에 `tfplan`, `*.tfplan`을 넣었다.

**4) 잠금: `use_lockfile = true`**
- Terraform 1.10부터 S3 backend가 S3에 `.tflock` 파일을 만들어 잠근다. DynamoDB 락 테이블이 필요 없다 (`terraform/backend.hcl.example`).

**5) 보호 장치 두 개**
- `prevent_destroy = true` (`state_bucket.tf`): 이 리소스를 지우는 plan이 나오면 **plan 단계에서 에러**를 낸다.
- `precondition` (`github_oidc.tf`): `github_repos`가 비어 있으면 apply 전에 에러를 낸다.

**6) lock 파일과 플랫폼 해시** (`.terraform.lock.hcl`)
- provider 버전(`6.75.0`)과 **해시**(파일 지문)를 적어 둔다. 다음 init 때 받은 파일이 같은 것인지 검사한다. 공급망 공격과 "내 PC에선 되는데" 문제를 막는다.
- 해시는 OS·CPU별로 다르다. 처음에는 내 Mac(`darwin_arm64`) 해시만 들어간다. 팀원이 Windows WSL(Linux)이라서 미리 넣었다:
  ```bash
  terraform providers lock -platform=darwin_arm64 -platform=linux_amd64 \
    -platform=linux_arm64 -platform=windows_amd64
  ```
  lock 파일의 `h1:` 줄이 4개인 이유다. (`zh:`는 레지스트리가 공개한 배포 파일 체크섬)

### 우리 프로젝트에서 어디에 있나
- `terraform/bootstrap/versions.tf`: `backend "s3" {}`와 "새 계정에서 처음 만들 때" 절차 주석
- `Makefile`: `bootstrap: init-bootstrap`, `init-%`의 `-reconfigure -backend-config=../backend.hcl -backend-config="key=$*/terraform.tfstate"`
- 일지: [bootstrap apply](../worklog/2026-12-23-bootstrap-apply.md), 결정: [ADR-013](../02-decision-log.md#adr-013), 대안 비교: [infra-core 일지](../worklog/2026-12-23-infra-core-bootstrap.md)의 A/B/C안
- 관찰만 한 것: 옮긴 state의 lineage가 원본과 다르고 serial이 1부터 시작했다. `No changes`라 문제는 없었지만 **원인은 확인 필요**.

### 흔한 오해
- **"state는 캐시라 지워도 다시 만들어진다"** → 아니다. 지우면 Terraform은 리소스를 잊는다. 되살리려면 리소스 20개를 하나씩 `import`해야 한다 (ADR-013 대안 C).
- **"`prevent_destroy`면 버킷은 절대 안 지워진다"** → Terraform의 plan만 막는다. 코드에서 그 줄이나 리소스 블록을 지우면 보호도 사라지고, 콘솔이나 CLI로 지우는 것은 막지 못한다.
- **"`-reconfigure`는 위험한 옵션이다"** → 옵션 자체가 아니라 **언제 쓰느냐**의 문제다. 이전할 때만 위험하다.
- **"apply 성공 = 끝"** → 우리는 이전 뒤 `plan`의 `No changes.`로 한 번 더 검증했다. "적용됐다"와 "장부가 맞다"는 다른 확인이다.

---

## 4. bootstrap 리소스

### 한 줄 요약
**bootstrap은 `make down`으로도 지우지 않는 상시 레이어다. state 금고(S3), 이미지 창고(ECR 5개), CI 출입증(GitHub OIDC 역할) 세 가지를 만든다. 리소스 20개, 월 $1 미만.**

### 왜 필요한가
- 나머지 레이어(10~40)는 자주 만들고 지운다. 그 레이어들의 장부와, 앱 이미지, CI 권한은 지우면 안 되므로 따로 둔다.

### 핵심: S3 state 버킷 보호 4종 (+ 2)

```text
              ┌─────────── awsproject-tfstate-<account_id> ───────────┐
  실수로 덮어씀 → │ ① versioning        이전 버전으로 되돌린다              │
  디스크 도난   → │ ② SSE (AES256)      저장할 때 암호화                    │
  공개 실수     → │ ③ public access block 4종  공개 ACL/정책을 막고 무시     │
  도청          → │ ④ TLS 강제 정책      HTTPS가 아닌 요청은 Deny            │
                │ + BucketOwnerEnforced  ACL 끄기, 권한은 IAM/정책으로만    │
                │ + lifecycle           이전 버전은 최근 10개 + 90일까지     │
                │ + prevent_destroy     Terraform으로 못 지우게              │
                └──────────────────────────────────────────────────────┘
```

| 코드 (`state_bucket.tf`) | 막는 것 |
|---|---|
| `versioning_configuration { status = "Enabled" }` | 잘못된 apply로 state가 깨지거나 지워져도 이전 버전 복구 |
| `sse_algorithm = "AES256"` | 저장된 state가 평문으로 남는 것. KMS는 월 $1 + 요청 비용이라 SSE-S3로 충분하다고 판단 |
| `block_public_acls`, `ignore_public_acls` | 새 공개 ACL 설정을 거부 / 이미 있는 공개 ACL을 무시 |
| `block_public_policy`, `restrict_public_buckets` | 공개 버킷 정책을 거부 / 공개 정책이 있어도 외부 접근 제한 |
| `aws:SecureTransport = false` 이면 `Deny s3:*` | HTTP(암호화 안 된 연결)로 state를 주고받는 것. Deny는 Allow보다 항상 이긴다 |
| `noncurrent_days = 90`, `newer_noncurrent_versions = 10` | 버전이 끝없이 쌓여 비용이 느는 것 |

- 버킷 이름에 계정 ID를 붙인 이유: S3 버킷 이름은 **전 세계에서 유일**해야 한다. 코드에는 계정 ID를 적지 않고 `data.aws_caller_identity`로 가져온다 (`main.tf`).

### 핵심: ECR 5개

| 코드 (`ecr.tf`) | 의미 |
|---|---|
| `image_tag_mutability = "IMMUTABLE"` | 같은 태그로 **다른 이미지를 덮어쓸 수 없다** |
| `force_delete = false` | 이미지가 남아 있으면 저장소 삭제가 실패한다 |
| `scan_on_push = true` | push할 때 기본(무료) 취약점 스캔 |
| lifecycle `imageCountMoreThan = 10` | 저장소마다 최근 10개만 남긴다 (비용) |

- **IMMUTABLE과 GitOps**: Phase 3에서 CI가 커밋 SHA로 태그를 달고 `gitops/`의 태그를 바꾼다 ([ADR-009](../02-decision-log.md#adr-009)). Git에 `orders:abc123`이라고 적혀 있으면 그 태그는 **영원히 같은 이미지**여야 한다. 덮어쓸 수 있으면 "Git이 진실"이라는 전제와 롤백이 무너진다. 대가: `latest` 같은 움직이는 태그는 못 쓴다.
- 이름 규칙: upstream 이미지 이름을 따라 `retail-store-sample-cart`(단수) ([계약](../04-interface-contract.md) §3).

### 우리 프로젝트에서 어디에 있나
- 코드: `terraform/bootstrap/state_bucket.tf`, `ecr.tf`, `github_oidc.tf`, `main.tf`, `outputs.tf`
- 결과 증빙: [bootstrap-output.txt](../assets/phase0/bootstrap-output.txt) (계정 ID 가림)
- apply 후 AWS CLI로 확인한 것: versioning, 공개 차단 4종, AES256, ECR 5개 IMMUTABLE, OIDC sub ([bootstrap apply 일지](../worklog/2026-12-23-bootstrap-apply.md))

### 흔한 오해
- **"S3는 기본으로 비공개니까 public access block은 필요 없다"** → 기본이 비공개여도 나중에 누군가 정책이나 ACL을 실수로 바꿀 수 있다. 4종은 그 **실수까지** 막는 안전핀이다.
- **"암호화했으니 TLS 정책은 필요 없다"** → SSE는 **저장할 때**, TLS는 **주고받을 때** 암호화다. 서로 다른 구간이다.
- **"lifecycle 10개면 버전 관리가 10개로 제한된다"** → 현재 버전은 지우지 않는다. **이전 버전** 중 최근 10개는 기간과 상관없이 남기고, 그 이상이면서 90일 지난 것만 지운다.
- **"ECR lifecycle은 태그 있는 이미지만 센다"** → `tagStatus = "any"`라 태그 없는 것도 센다. buildx의 attestation 이미지가 개수에 어떻게 잡히는지는 **Phase 3에서 확인 필요** (infra-core 일지).

---

## 5. GitHub OIDC

### 한 줄 요약
**GitHub Actions가 "나는 snowkwon420/awsproject의 main 브랜치 워크플로다"라는 서명된 토큰을 내밀면, AWS가 그것을 검증하고 1회용 임시 키를 준다. GitHub에 AWS 키를 저장하지 않는다.**

### 왜 필요한가
- 예전 방식: IAM 사용자 액세스 키를 GitHub Secrets에 넣는다. 키가 **영구적**이라, 유출되면 누가 언제든 쓸 수 있고 사람이 직접 교체해야 한다.
- OIDC 방식: 저장된 키가 없다. 워크플로가 돌 때마다 새 토큰과 짧은 임시 키가 생기고, 끝나면 쓸모없어진다.

### 핵심

```text
GitHub Actions 워크플로 (main 브랜치)
   │ ① GitHub이 서명한 JWT 토큰 발급
   │    aud = sts.amazonaws.com
   │    sub = repo:snowkwon420/awsproject:ref:refs/heads/main
   ▼
AWS STS  AssumeRoleWithWebIdentity
   │ ② 토큰 서명 확인 (등록한 OIDC 공급자 token.actions.githubusercontent.com)
   │ ③ 역할의 "신뢰 정책" 조건 확인: aud 같나? sub가 허용 목록에 있나?
   ▼
임시 자격 증명 → ④ 역할의 "권한 정책" 안에서만 행동 (ECR push 5개 저장소)
```

| | 신뢰 정책 (trust policy) | 권한 정책 (permission policy) |
|---|---|---|
| 질문 | **누가** 이 역할을 맡을 수 있나 | 맡은 뒤 **무엇을** 할 수 있나 |
| 우리 코드 | `data.aws_iam_policy_document.github_actions_trust` | `data.aws_iam_policy_document.ecr_push` |
| 비유 | 출입증을 누구에게 발급하나 | 출입증으로 어느 방에 들어가나 |

| 조건 | 확인하는 것 | 없으면 |
|---|---|---|
| `aud` = `sts.amazonaws.com` | 이 토큰이 **AWS용**으로 발급됐나 | 다른 서비스용 토큰을 재사용할 여지 |
| `sub` = `repo:<owner/repo>:ref:refs/heads/main` | **어느 레포·브랜치**에서 왔나 | **GitHub의 모든 레포**가 내 역할을 맡을 수 있다 |

### 우리 프로젝트에서 어디에 있나
- `terraform/bootstrap/github_oidc.tf`
  - `aws_iam_openid_connect_provider.github`: 계정당 URL 하나. thumbprint는 생략 (AWS가 신뢰 CA로 직접 검증)
  - `setproduct(var.github_repos, var.github_oidc_sub_contexts)`: 레포 2개 × 컨텍스트 1개 = sub 2개
  - 권한: `ecr:GetAuthorizationToken`(Resource `*`, 저장소 단위로 제한할 수 없는 API) + push 5개 액션(저장소 ARN으로 제한)
- `terraform/bootstrap/variables.tf`: `github_repos`는 와일드카드 금지, `github_oidc_sub_contexts`는 `*` 금지 (validation)
- 역할 이름: `retail-github-actions` ([bootstrap-output.txt](../assets/phase0/bootstrap-output.txt))
- 판단 기록: 지시는 `repo:<repo>:*`였지만 **main 브랜치로 더 좁혔다** ([infra-core 일지](../worklog/2026-12-23-infra-core-bootstrap.md) "OIDC sub 좁히기")

### 흔한 오해
- **"`aud`만 확인하면 충분하다"** → `aud`는 GitHub의 모든 워크플로 토큰에 똑같이 들어간다. **`sub`가 실제 문지기**다.
- **"`repo:me/app:*`이면 내 레포니까 안전하다"** → 그 레포의 **아무 브랜치**(협업자의 실험 브랜치 포함)에서 돈 워크플로가 역할을 맡는다.
- **"워크플로에 `environment:`를 붙여도 sub는 그대로다"** → GitHub Environment를 쓰는 job은 sub가 `repo:<repo>:environment:<이름>` 형식으로 바뀐다. 지금 허용 목록(`ref:refs/heads/main`)과 맞지 않아 실패한다. 그래서 변수 설명에 `environment:prod` 추가 방법을 적어 뒀다.
- **"OIDC 역할 = IRSA"** → 원리(OIDC 토큰 → AssumeRoleWithWebIdentity)는 같지만, 우리는 **파드** 쪽은 IRSA 대신 Pod Identity를 쓴다 ([pod-identity-vs-irsa](../concepts/pod-identity-vs-irsa.md)).

---

## 6. 협업 장치

### 한 줄 요약
**사람 2명과 에이전트 여러 개가 같은 레포를 동시에 고친다. 폴더는 worktree로 나누고, 주고받는 값은 계약 문서로 먼저 고정하고, `main`은 PR과 리뷰로만 바뀌게 막는다.**

### 왜 필요한가
- 지금도 Wave 1 에이전트 3개가 각자 worktree(`feat/network-eks`, `feat/data`, `feat/platform-gitops`)에서 일하고 있다. 한 폴더에서 하면 변경이 섞인다.
- 레포가 **public**이라 실수로 민감한 값이 `main`에 들어가면 바로 공개된다.

### 핵심

```text
                 ┌── worktree A (feat/network-eks)  ─┐
레포 .git 하나 ──┼── worktree B (feat/data)          ─┼─ PR ─▶ 리뷰 1명 ─▶ main
 (객체 공유)     └── worktree C (feat/platform-gitops)┘          (force push 금지)
                         ▲
              04-interface-contract.md (output 이름, 형식을 먼저 합의)
```
- worktree 기초는 [git-worktree-and-subagents](../concepts/git-worktree-and-subagents.md)에 있다.
- **계약 문서**: 상대 코드가 아직 없어도 output 이름만 맞으면 각자 쓸 수 있다. 이번 bootstrap에서도 OIDC 역할 이름을 계약에 추가했다 (커밋 `717e23d`).
- **`main` 보호** ([00-roadmap](../00-roadmap.md) Phase 0, [05-agent-workflow](../05-agent-workflow.md) 규칙 6): PR 필수, 리뷰 1명, force push 금지.
- **관리자 bypass 메시지**: 레포 관리자(나)가 보호 규칙을 무시하고 `main`에 직접 push하면, GitHub은 push를 받아 주면서 "규칙을 위반했지만 **우회를 허용했다**(Bypassed rule violations)"는 취지의 메시지를 보여 준다. 즉 **"규칙이 통과됐다"가 아니라 "규칙을 어겼는데 관리자라 봐줬다"**는 뜻이다. 혼자 작업할 땐 편하지만, 팀원에게는 같은 예외가 없다. 관리자도 막으려면 보호 규칙에서 관리자 포함(우회 금지) 옵션을 켠다.
  - 확인 필요: 이 프로젝트에서 실제로 본 메시지 원문은 기록에 없다. 다음에 보면 원문을 작업 일지에 붙인다.

### 흔한 오해
- **"보호 규칙을 켰으니 나도 PR을 거쳐야 한다"** → 설정에 따라 관리자는 우회할 수 있다. 메시지를 읽고 판단한다.
- **"public 레포라도 계정 ID 정도는 괜찮다"** → 이 프로젝트 규칙은 계정 ID, 이메일, 포털 URL을 가린다 ([05-agent-workflow](../05-agent-workflow.md) 규칙 6). 그래서 증빙 파일에 `<ACCOUNT_ID>`가 있다.
- **"worktree마다 lock 파일이 달라도 된다"** → 같은 provider 버전과 해시를 써야 한다. 다르면 병합할 때 충돌하거나 팀원 init이 달라진다.

---

## 7. 비용

### 한 줄 요약
**예산 알림은 화재 경보기이지 스프링클러가 아니다. 돈이 나가는 것을 알려 줄 뿐 막지 않는다. 진짜 절약은 `make down`과 버전 선택에서 나온다.**

### 왜 필요한가
- 개인 카드로 실습한다. 리소스를 띄워 두고 잊으면 요금이 계속 나간다.
- EKS 버전을 잘못 고르면 컨트롤 플레인 요금이 시간당 $0.10 → $0.60 (6배)가 된다.

### 핵심
- **예산 2개** (관리 계정 콘솔): `zero-spend`(1센트라도 나오면), `awsproject-monthly`($50, 수신자 2명). 관리 계정의 예산은 **조직 전체 비용을 합산**한다. 그래서 bootstrap Terraform(멤버 계정)에서 Budgets를 만들던 계획을 뺐다 (ADR-012).
- **지금 상시 비용**: S3 state, ECR(비어 있음), IAM OIDC → 월 $1 미만 ([03-cost-guardrails](../03-cost-guardrails.md)).
- **EKS 버전 N-1 = 1.36**: 2026-12-23 조회 결과 ([eks-versions.txt](../assets/phase0/eks-versions.txt))
  ```text
  1.37  STANDARD_SUPPORT  2027-12-01  ← N (최신 표준 지원)
  1.36  STANDARD_SUPPORT  2027-08-02  ← N-1 (우리가 고른 것)
  1.34  EXTENDED_SUPPORT  ...         ← 금지 (6배 요금)
  ```
  1.36으로 시작하면 Phase 2에서 1.37로 올리는 연습을 할 수 있고, 표준 지원이 2027-08-02까지라 프로젝트 기간에 연장 지원 요금을 피할 수 있다. 수명 주기 기초는 [eks-version-lifecycle](../concepts/eks-version-lifecycle.md).
  - 확인 필요: 20-eks의 `terraform.tfvars`에 실제로 `1.36`을 넣었는지 (예시 파일은 아직 `1.xx`)

### 흔한 오해
- **"$50 예산을 걸었으니 $50 넘게는 안 나간다"** → 아니다. 알림만 온다. AWS Budgets에는 정책을 자동으로 거는 "예산 작업(Budget actions)" 기능도 있지만 이 프로젝트는 쓰지 않는다.
- **"무료 플랜이면 요금 걱정이 없다"** → 무료 플랜은 Identity Center 같은 서비스 자체를 막았다 (TS-001). 업그레이드는 되돌릴 수 없다.
- **"리소스를 다 지우면 $0"** → bootstrap은 일부러 남긴다. 그리고 LBC가 만든 ALB처럼 Terraform 장부에 없는 리소스는 따로 확인해야 한다 ([03-cost-guardrails](../03-cost-guardrails.md) §4).

---

## 스스로 설명해 보기 (각 30초)
1. `assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/snowkwon`을 처음 보는 사람에게 설명하기
2. "IMDS 에러가 났어요"라는 팀원에게 무엇부터 확인하라고 할지
3. bootstrap state를 S3로 옮긴 절차와, 그 뒤 무엇으로 검증했는지
4. GitHub OIDC 역할에 `sub` 조건이 없으면 무슨 일이 생기는지
