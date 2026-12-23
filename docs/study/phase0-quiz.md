---
title: "phase0-quiz"
type: study
phase: 0
tags:
  - study
  - quiz
  - aws-account
  - terraform
  - github-oidc
updated: 2026-12-23
---

# Phase 0 퀴즈

> 범위: Phase 0에서 실제로 한 일 (계정 구조, SSO, bootstrap apply, state 이전). [Wave 0 퀴즈](wave0-quiz.md)와 겹치지 않게 냈다.
> 먼저 [Phase 0 학습 가이드](phase0-study-guide.md)를 읽고, 답을 **소리 내어 또는 글로** 말한 다음 펼친다.
> 유형: 개념 확인 / 에러 원인 / 코드 한 줄 / 면접형 서술

## 문제

### Q1. 세 가지 "계정" (개념)
팀원이 "제 AWS 계정 이메일 알려 드릴 테니 조직에 초대해 주세요"라고 했다. 그대로 하면 어떻게 되나? 팀원이 `awsproject-dev`에서 작업하게 하려면 무엇을 만들어야 하나?
관련: [가이드 1](phase0-study-guide.md#1-aws-계정-구조)

<details>
<summary>답과 해설</summary>

- 그대로 하면 팀원의 **독립 AWS 계정이 우리 조직의 멤버 계정**이 된다. 팀원 계정의 요금을 내가 내게 될 뿐, 팀원이 `awsproject-dev`에 들어오는 것은 아니다.
- 만들 것: **IAM Identity Center 사용자**. 그 사용자를 그룹 `awsproject-admins`에 넣으면, 그룹에 할당된 권한 세트(`AdministratorAccess`)로 `awsproject-dev`에 로그인한다.
- 비유: AWS 계정 = 건물, IAM 사용자 = 건물 하나의 열쇠, Identity Center 사용자 = 여러 건물 사원증. 팀원에게 필요한 건 건물이 아니라 사원증이다.
</details>

### Q2. ARN 읽기 (개념)
`aws sts get-caller-identity`의 결과다. 각 부분의 뜻을 말하고, 왜 `:user/`가 아니라 `:assumed-role/`인지 설명하라.
```text
arn:aws:sts::<ACCOUNT_ID>:assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/snowkwon
```
관련: [가이드 1](phase0-study-guide.md#1-aws-계정-구조)

<details>
<summary>답과 해설</summary>

- `sts`: 임시 자격 증명을 주는 서비스. `<ACCOUNT_ID>`: 멤버 계정 `awsproject-dev`의 ID.
- `AWSReservedSSO_AdministratorAccess_xxxx`: 권한 세트 `AdministratorAccess`를 이 계정에 할당할 때 **자동으로 생긴 IAM 역할**. 우리가 직접 만들지 않았다.
- `snowkwon`: 세션 이름 = Identity Center 사용자 이름. CloudTrail에서 사람별로 구분되는 근거.
- `assumed-role`: Identity Center 로그인은 IAM 사용자로 들어가는 게 아니라 **역할을 임시로 맡는 것**이다. 영구 키가 없고 세션(8시간)이 지나면 끝난다.
- 덤: Organizations 화면의 **Root**는 이 ARN과 무관하다. 조직 트리 최상위 폴더 이름이지 root 사용자가 아니다.
</details>

### Q3. "Complete your account setup" (에러 원인, TS-001)
Identity Center를 열 때마다 아래 페이지가 나왔다. 2일 동안 "무료 플랜 업그레이드" 경로를 찾다가 결국 다른 곳에서 풀렸다. **에러 문장 안에 이미 있던 힌트**는 무엇이었고, 처음부터 어떻게 접근했으면 빨랐을까?
```text
If we have directed you to this page, then you have either not finished registering, or your account is currently on free plan.
```
관련: [가이드 1](phase0-study-guide.md#1-aws-계정-구조), [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md)

<details>
<summary>답과 해설</summary>

- 힌트: 원인 후보가 **두 개**(`not finished registering` / `on free plan`) 적혀 있었다. 실제 원인은 앞쪽, **계정 등록 절차 미완료**였다. root로 "고급 기능" 등록과 이메일 인증을 끝까지 하자 Identity Center가 열렸다 (가설 9).
- 빨랐을 방법: 페이지의 체크리스트(가입 정보, 이메일 요청, 결제 수단 인증)를 **하나씩 지워 나가는 것**. 처음 떠오른 가설(무료 플랜)에만 매달리지 않는다.
- 같이 배운 것: 버튼(Upgrade plan)이 콘솔 홈으로 돌아가는 반복, CloudShell도 시작되지 않음 → 계정 자체가 제한 상태라는 신호였다. "화면의 계정 2개"는 조직 목록이 아니라 **멀티 세션 화면**이었다.
</details>

### Q4. 노트북에서 EC2 IMDS? (에러 원인, TS-002)
`terraform plan`을 직접 실행했더니 아래 에러가 났다. 같은 코드를 `make` 경유로 돌리면 문제없었다. ① 왜 EC2가 아닌데 IMDS가 나오나 ② 왜 `make`는 괜찮았나 ③ 다음에 이 에러를 보면 무엇부터 확인하나?
```text
Error: failed to refresh cached credentials, no EC2 IMDS role found, operation error ec2imds: GetMetadata, request canceled, context deadline exceeded
```
관련: [가이드 2](phase0-study-guide.md#2-자격-증명), [TS-002](../troubleshooting/TS-002-terraform-no-credentials-imds.md)

<details>
<summary>답과 해설</summary>

1. AWS SDK는 환경 변수 → 프로필(`AWS_PROFILE`, 없으면 `default`) → 컨테이너/웹 ID → **EC2 IMDS** 순서로 자격 증명을 찾는다. 그 터미널은 `~/.zshrc`를 고치기 전에 열어서 `AWS_PROFILE`이 비어 있었고, 우리 설정에는 `default` 프로필도 없다. 끝까지 못 찾아 마지막 IMDS(169.254.169.254)에 물었고, 노트북에는 응답할 곳이 없어 시간 초과가 났다. **IMDS 에러 = "자격 증명을 끝까지 못 찾았다"는 뜻.**
2. `Makefile`의 `export AWS_PROFILE ?= awsproject`. `?=`는 값이 비어 있을 때만 넣는다. 그래서 `make`로 실행한 terraform은 프로필을 받는다.
3. `echo $AWS_PROFILE` → `aws sts get-caller-identity` (프로필이 맞나, 세션 8시간이 살아 있나) → 필요하면 `aws sso login`.
- 틀린 가설도 기록에 남았다: "SSO 세션 만료"는 아니었다 (프로필만 잡자 바로 성공).
</details>

### Q5. 글로벌 서비스, 리전 서비스, 그리고 예산 (개념)
① Identity Center를 "서울, 단일 리전"으로 켰다. IAM이나 Organizations와 무엇이 다른가? ② 원래 bootstrap Terraform에서 Budgets를 만들 계획이었는데 뺐다. 이유는? ③ `awsproject-monthly` 예산 $50을 넘기면 리소스가 멈추나?
관련: [가이드 1](phase0-study-guide.md#1-aws-계정-구조), [가이드 7](phase0-study-guide.md#7-비용)

<details>
<summary>답과 해설</summary>

1. IAM, Organizations, Billing은 **글로벌 서비스**라 콘솔 리전 표시가 "글로벌"로 고정된다. Identity Center는 **리전 서비스**라 처음 켠 리전(서울)에 인스턴스가 고정된다. 다른 리전 콘솔에서 찾으면 안 보일 수 있다.
2. 예산은 **관리 계정**에서 만들면 조직 전체 비용을 합산해서 본다. bootstrap은 **멤버 계정**에 리소스를 만들기 때문에 거기서 만들면 그 계정만 본다. 그래서 관리 계정 콘솔에서 직접 만들고 Terraform에서는 뺐다 (ADR-012).
3. **멈추지 않는다.** 예산은 경고(메일)일 뿐이다. 진짜 절약 장치는 `make down`, 연장 지원 버전 금지, 에이전트 apply 금지다.
</details>

### Q6. `prevent_destroy` (코드 한 줄)
`state_bucket.tf`의 이 블록은 무엇을 막나? 그리고 **막지 못하는 것** 두 가지는?
```hcl
resource "aws_s3_bucket" "tfstate" {
  bucket = local.state_bucket_name
  lifecycle {
    prevent_destroy = true
  }
}
```
관련: [가이드 3](phase0-study-guide.md#3-terraform-state)

<details>
<summary>답과 해설</summary>

- 막는 것: 이 버킷을 **지우는 plan이 나오면 Terraform이 plan 단계에서 에러**를 낸다. `terraform destroy`나, 이름을 바꿔서 "지우고 다시 만들기"가 필요한 변경도 여기서 멈춘다.
- 왜 이 버킷만: 버킷이 사라지면 **모든 레이어의 state**를 잃는다. ADR-013 이후에는 bootstrap 자신의 state도 이 버킷에 있다.
- 막지 못하는 것: ① 코드에서 `prevent_destroy` 줄이나 리소스 블록을 **지우면** 보호도 사라진다 ② 콘솔이나 `aws s3 rb`처럼 **Terraform 밖**에서 지우는 것.
- ECR은 `prevent_destroy` 대신 `force_delete = false`(이미지가 있으면 삭제 실패)로 보호한다.
</details>

### Q7. state 버킷 보호 (코드 한 줄)
아래 두 설정은 각각 어떤 사고를 막나? "SSE(AES256)로 이미 암호화하는데 아래 정책이 왜 또 필요하냐"는 질문에 답하라.
```hcl
condition {
  test     = "Bool"
  variable = "aws:SecureTransport"
  values   = ["false"]
}
```
```hcl
restrict_public_buckets = true
```
관련: [가이드 4](phase0-study-guide.md#4-bootstrap-리소스)

<details>
<summary>답과 해설</summary>

- `aws:SecureTransport = false`일 때 `Deny s3:*`: HTTPS가 아닌 요청(평문 HTTP)으로 state를 주고받는 것을 막는다. Deny는 어떤 Allow보다 우선한다.
- SSE와의 차이: SSE는 **저장할 때(디스크)**, TLS는 **주고받을 때(네트워크)** 암호화다. 구간이 다르다. state에는 비밀번호가 평문으로 들어가므로 둘 다 필요하다.
- `restrict_public_buckets`: 버킷에 공개 정책이 붙더라도 외부(익명) 접근을 제한한다. 나머지 3개(`block_public_acls`, `ignore_public_acls`, `block_public_policy`)와 함께 "누군가 실수로 공개 설정을 해도" 공개되지 않게 하는 안전핀이다.
</details>

### Q8. `-reconfigure`로 옮겼다면? (에러 원인, 가상 상황)
bootstrap을 local state로 apply한 뒤, S3로 옮기면서 실수로 `-migrate-state` 대신 `-reconfigure`를 썼다고 하자. ① `terraform plan`에 무엇이 나오나 ② 그대로 apply하면? ③ 그런데 지금 Makefile `init-%`는 `-reconfigure`를 쓴다. 왜 괜찮나?
관련: [가이드 3](phase0-study-guide.md#3-terraform-state)

<details>
<summary>답과 해설</summary>

1. `-reconfigure`는 기존 local state를 **무시**한다. S3의 `bootstrap/terraform.tfstate`는 비어 있으므로 Terraform은 "만든 게 없다"고 보고 **`20 to add`** 를 보여 준다.
2. 이미 같은 이름의 버킷, ECR 저장소, OIDC 공급자(계정당 URL 하나)가 있으므로 생성이 이름 충돌로 실패한다. 이름이 겹치지 않는 리소스가 있었다면 **중복 생성**됐을 것이다. 어느 쪽이든 장부와 실제가 어긋난다.
3. 이전이 **이미 끝나서** state가 S3에 있다. 지금 `-reconfigure`는 레이어를 오가며 init할 때 이전 backend 설정을 무시하고 새로 잡는 용도라 잃을 것이 없다. 위험은 "local → S3로 옮기는 순간"에만 있다.
- 실제로 한 일: `-migrate-state` → `plan` = `No changes.` → local state 삭제(백업 보관). 일지에 적힌 "검증은 No changes로"가 이 함정을 잡는 장치다.
</details>

### Q9. `plan -out`과 `No changes` (개념)
① `terraform plan -out=tfplan` → `terraform apply tfplan`이 그냥 `terraform apply`보다 나은 점은? ② `tfplan`을 `.gitignore`에 넣은 이유는? ③ state 이전 후 `plan` 결과가 `No changes.`라는 것은 무엇을 증명하나?
관련: [가이드 3](phase0-study-guide.md#3-terraform-state)

<details>
<summary>답과 해설</summary>

1. 검토한 계획 **그대로만** 적용된다. 그냥 `apply`는 그 순간 plan을 다시 계산하므로, 검토 이후 코드나 상태가 바뀌었다면 내가 본 것과 다른 변경이 들어갈 수 있다.
2. plan 파일에는 민감한 값이 평문으로 들어갈 수 있다. 레포가 public이라 더 조심한다.
3. **코드 = state(장부) = 실제 AWS**가 일치한다는 뜻. 이전 과정에서 장부가 빠지거나 깨졌다면 `add`나 `destroy`가 보였을 것이다.
- 확인 필요로 남긴 것: 이전한 state의 lineage가 원본과 다르고 serial이 1부터 시작했다. `No changes`라 문제는 없었지만 원인은 아직 모른다.
</details>

### Q10. `IMMUTABLE` 태그 (코드 한 줄)
`ecr.tf`의 `image_tag_mutability = "IMMUTABLE"`은 무엇을 막나? GitOps와 어떤 관계인가? 대신 포기한 것은?
관련: [가이드 4](phase0-study-guide.md#4-bootstrap-리소스)

<details>
<summary>답과 해설</summary>

- 막는 것: 이미 있는 태그(예: `orders:abc123`)로 **다른 이미지를 push해서 덮어쓰는 것**.
- GitOps 관계: Phase 3에서 CI가 커밋 SHA로 태그를 달고, `gitops/`의 이미지 태그를 바꾸고, ArgoCD가 그 태그로 배포한다 (ADR-009). 태그를 덮어쓸 수 있으면 Git에 적힌 버전과 실제 실행 이미지가 달라져 **"Git이 진실"** 이라는 전제가 깨지고, 롤백(이전 태그로 되돌리기)도 믿을 수 없다.
- 포기한 것: `latest`처럼 계속 움직이는 태그. 꼭 필요하면 `IMMUTABLE_WITH_EXCLUSION`으로 특정 태그만 예외를 둘 수 있다 (infra-core 일지).
- 같이 있는 lifecycle(`imageCountMoreThan = 10`)은 저장 비용을 묶는다.
</details>

### Q11. `sub` 조건 (코드 한 줄)
신뢰 정책의 이 조건을 지우면 어떻게 되나? 값을 `repo:snowkwon420/awsproject:*`로 바꾸면? 나중에 워크플로 job에 `environment: prod`를 붙였더니 역할을 못 맡는다면 왜인가?
```hcl
condition {
  test     = "StringLike"
  variable = "token.actions.githubusercontent.com:sub"
  values   = local.github_oidc_subjects   # repo:<repo>:ref:refs/heads/main
}
```
관련: [가이드 5](phase0-study-guide.md#5-github-oidc)

<details>
<summary>답과 해설</summary>

- 지우면: `aud = sts.amazonaws.com`은 GitHub의 모든 워크플로 토큰에 똑같이 들어가므로, **GitHub의 아무 레포**의 워크플로가 우리 역할을 맡아 ECR에 push할 수 있다.
- `:*`이면: 우리 레포의 **아무 브랜치**(협업자의 실험 브랜치, 같은 레포 안의 PR 브랜치)에서 돈 워크플로도 맡을 수 있다. 그래서 infra-core가 지시보다 더 좁혀 main만 허용했고, `variables.tf`의 validation이 `*`를 막는다.
- `environment: prod`: Environment를 쓰는 job의 토큰은 sub가 `repo:<repo>:environment:prod` 형식으로 바뀐다. 허용 목록에 `ref:refs/heads/main`만 있으니 맞지 않는다. `github_oidc_sub_contexts`에 `environment:prod`를 추가해야 한다.
</details>

### Q12. 신뢰 정책 vs 권한 정책 (개념)
`github_oidc.tf`에는 정책 문서가 두 개 있다. 각각 무엇을 정하나? 권한 정책에서 `ecr:GetAuthorizationToken`만 `resources = ["*"]`인 이유는?
관련: [가이드 5](phase0-study-guide.md#5-github-oidc), [github-oidc 노트](../concepts/github-oidc.md)

<details>
<summary>답과 해설</summary>

- `github_actions_trust`(신뢰 정책, `assume_role_policy`): **누가** 이 역할을 맡을 수 있나. OIDC 공급자(Federated) + `aud` + `sub` 조건.
- `ecr_push`(권한 정책, `aws_iam_role_policy`): 맡은 뒤 **무엇을** 할 수 있나. push에 필요한 5개 액션을 우리 ECR 저장소 5개 ARN에만.
- 둘 다 좁혀야 최소 권한이다. 신뢰만 좁고 권한이 넓으면 정해진 워크플로가 너무 많은 일을 하고, 권한만 좁고 신뢰가 넓으면 아무나 그 일을 한다.
- `GetAuthorizationToken`: ECR 로그인 토큰 발급은 특정 저장소에 묶이지 않는 API라 리소스 단위로 제한할 수 없다. 그래서 따로 statement(`EcrLogin`)로 분리했다.
</details>

### Q13. lock 파일의 해시 (개념)
`.terraform.lock.hcl`에 `h1:` 해시가 4줄 있다. 왜 4개인가? 이걸 미리 넣지 않았다면 팀원(Windows WSL)에게 어떤 일이 생길 수 있나?
관련: [가이드 3](phase0-study-guide.md#3-terraform-state)

<details>
<summary>답과 해설</summary>

- lock 파일은 provider 버전(`6.75.0`)과 **파일 지문(해시)** 을 적어, 다음 init 때 같은 파일을 받았는지 검사한다. 해시는 OS·CPU마다 다르다.
- 4개: `terraform providers lock -platform=...`으로 `darwin_arm64`(내 Mac), `linux_amd64`, `linux_arm64`, `windows_amd64`를 넣었기 때문이다. WSL은 Linux다.
- 안 넣었다면: 팀원이 init할 때 lock 파일에 자기 플랫폼 해시가 추가되어 **불필요한 변경(diff)** 이 생기거나, 환경에 따라 해시가 맞지 않는다는 에러가 날 수 있다 (확인 필요: 실제로 어느 쪽인지는 팀원 환경에서 확인).
- 같이 배운 것: `brew install` 한 줄에 없는 패키지(tflint)가 섞이면 나머지(kubectl)도 설치되지 않았다. 설치 후 `--version`으로 확인한다.
</details>

### Q14. 협업 장치 (개념)
① 레포 관리자인 내가 `main`에 직접 push했는데 "Bypassed rule violations"라는 메시지와 함께 push가 됐다. 이 메시지의 뜻은? 팀원도 같은 방식으로 push할 수 있나? ② Wave 1 에이전트 3개가 같은 폴더에서 브랜치만 바꿔 가며 일하지 않는 이유를 한 문장으로.
관련: [가이드 6](phase0-study-guide.md#6-협업-장치)

<details>
<summary>답과 해설</summary>

1. "규칙을 **통과**했다"가 아니라 "규칙을 **어겼지만 관리자라서 우회를 허용**했다"는 뜻이다. 보호 규칙(PR 필수, 리뷰 1명)은 관리자 우회가 허용된 설정이면 관리자에게만 예외가 된다. 팀원은 PR과 리뷰를 거쳐야 한다. 관리자도 막으려면 보호 규칙에서 관리자 포함(우회 금지)을 켠다.
   - 확인 필요: 이 메시지 원문은 아직 기록에 없다. 실제로 보면 작업 일지에 붙인다.
2. 한 폴더에는 한 번에 한 브랜치만 체크아웃되므로 변경이 섞인다. worktree는 같은 `.git`을 공유하면서 브랜치마다 폴더를 나눈다 ([git-worktree-and-subagents](../concepts/git-worktree-and-subagents.md)).
</details>

---

## 면접형 서술 (2분 안에 말하기)

### I1. "팀원과 AWS를 어떻게 같이 썼나요? root나 키를 공유하지 않았나요?"
관련: [가이드 1](phase0-study-guide.md#1-aws-계정-구조), [가이드 2](phase0-study-guide.md#2-자격-증명)

<details>
<summary>답변 요점</summary>

- 구조: Organizations로 관리 계정(결제·조직 전용, root + MFA)과 멤버 계정 `awsproject-dev`(리소스 전용)를 나눴다. IAM Identity Center에 사람마다 사용자를 만들고, 그룹 → 권한 세트(8시간) → 멤버 계정으로 할당했다.
- 효과: 영구 키 없음(`aws configure sso` 프로필 `awsproject`), CloudTrail에 사람 이름이 남음, 사람이 빠지면 사용자만 비활성화.
- 대안과 버린 이유: IAM 사용자 + 액세스 키(빠르지만 영구 키 유출 위험), 단일 계정(관리 계정이 사고 범위에 들어감), 사람마다 계정(비용 2배) → [ADR-012](../02-decision-log.md#adr-012).
- 삽질: 계정 등록 미완료로 Identity Center가 2일간 열리지 않았다. 에러 문장의 원인 후보 두 개 중 하나에만 매달린 것이 교훈 → [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md).
- 다시 한다면: AdministratorAccess 대신 작업별 최소 권한 세트와 Terraform 전용 역할로 나눈다.
</details>

### I2. "Terraform state 버킷은 누가 만들었나요? 그 state는 어디 있나요?"
관련: [가이드 3](phase0-study-guide.md#3-terraform-state), [가이드 4](phase0-study-guide.md#4-bootstrap-리소스)

<details>
<summary>답변 요점</summary>

- 닭과 달걀: state 버킷도 Terraform으로 만들어야 하는데, 처음엔 버킷이 없으니 bootstrap만 local state로 첫 apply를 했다 (`plan -out` → 검토 → `apply tfplan`, 20개 생성).
- 이후 `terraform init -migrate-state`로 같은 버킷의 `bootstrap/terraform.tfstate`로 옮기고, `plan`이 `No changes.`인 것으로 검증한 뒤 local을 지웠다 (백업 보관) → [ADR-013](../02-decision-log.md#adr-013).
- 왜 옮겼나: local state는 한 사람 노트북에만 있다. 2인 협업이라 팀원도 같은 state를 봐야 하고, 분실하면 20개를 하나씩 import해야 한다. 대안 3개(A 이전 / B 백업 / C import)를 비교했다.
- 보호: versioning, SSE, 공개 차단 4종, TLS 강제, `use_lockfile` 잠금, `prevent_destroy`.
- 주의점: `-reconfigure`로 옮기면 20개를 새로 만들려 한다. 버킷이 자기 state를 담으므로 버킷을 지우려면 먼저 local로 되돌려야 한다.
</details>

### I3. "CI에서 AWS에 어떻게 인증하나요? 그 방식의 위험은?"
관련: [가이드 5](phase0-study-guide.md#5-github-oidc)

<details>
<summary>답변 요점</summary>

- GitHub OIDC: 워크플로가 GitHub이 서명한 토큰으로 `AssumeRoleWithWebIdentity`를 호출해 임시 자격 증명을 받는다. GitHub Secrets에 AWS 키가 없다.
- 신뢰 정책: `aud = sts.amazonaws.com`, `sub = repo:<owner/repo>:ref:refs/heads/main`. 처음 지시는 `repo:<repo>:*`였지만 아무 브랜치나 맡을 수 있어서 main으로 좁혔고, 변수 validation으로 `*`를 막았다.
- 권한 정책: ECR push 5개 액션을 저장소 5개에만 + `GetAuthorizationToken`.
- 남은 위험과 다음 단계: main에 병합되는 워크플로는 누구든 역할을 쓴다(그래서 main 보호와 리뷰가 함께 필요). 더 좁히려면 `job_workflow_ref`로 특정 워크플로 파일만 허용하거나 sub에 `repository_id`를 넣어 레포 이름 재사용을 막는다 → Phase 3에서 검토.
- 실제 결과: 역할은 만들었지만 **워크플로로 실제 push한 것은 아직 없다** (Phase 3). 해 보지 않은 것은 설계로만 말한다.
</details>

---

## 직접 해볼 실습 (조회만, 리소스를 만들지 않음)

### 실습 1. TS-002를 일부러 재현하기
```bash
env -u AWS_PROFILE aws sts get-caller-identity   # AWS_PROFILE을 뺀 채 실행
aws configure list                               # 지금 어떤 출처의 자격 증명을 쓰는지
aws sts get-caller-identity --query Arn --output text
```
- 관찰: 첫 명령의 에러 메시지가 TS-002와 같은가 다른가? (CLI와 Terraform은 SDK가 달라 문구가 다를 수 있다) 결과를 일지에 원문으로 남긴다.

### 실습 2. bootstrap 결과를 AWS에서 직접 확인하기
```bash
B=awsproject-tfstate-$(aws sts get-caller-identity --query Account --output text)
aws s3api get-bucket-versioning --bucket "$B"
aws s3api get-public-access-block --bucket "$B"
aws s3api get-bucket-policy --bucket "$B" --query Policy --output text
aws ecr describe-repositories --query 'repositories[].[repositoryName,imageTagMutability]' --output table
aws iam get-role --role-name retail-github-actions --query 'Role.AssumeRolePolicyDocument'
```
- 해 볼 것: 출력의 각 줄이 `state_bucket.tf`, `ecr.tf`, `github_oidc.tf`의 어느 코드에서 왔는지 짝지어 본다.
- 공개 레포 규칙: 출력을 증빙으로 남길 때 계정 ID를 `<ACCOUNT_ID>`로 가린다.

### 실습 3. state 장부 들여다보기
```bash
make -n bootstrap                       # 실제로 어떤 init 명령이 도는지 출력만 (-n)
make init-bootstrap
cd terraform/bootstrap && terraform state list | wc -l   # 20개인가?
terraform plan                          # 여전히 No changes. 인가?
```
- 해 볼 것: `terraform state list`의 리소스 이름을 보고 "이건 보호 4종 중 무엇인가"를 말해 본다.
- 주의: `apply`, `destroy`는 하지 않는다. `plan`이 `No changes.`가 아니면 무엇이 바뀌었는지 일지에 적는다 (drift 발견).
