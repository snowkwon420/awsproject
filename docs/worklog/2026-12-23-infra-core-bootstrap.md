---
title: "2026-12-23-infra-core-bootstrap"
type: worklog
phase: 1
author: infra-core
tags:
  - worklog
  - eks
  - terraform
date: 2026-12-23
---

# 2026-12-23 · Wave 1: bootstrap 레이어 코드 작성 (infra-core)

## 🎯 목표
- `terraform/bootstrap`의 TODO 구현: tfstate S3 버킷, ECR 5개, GitHub Actions OIDC 공급자와 역할
- apply는 하지 않는다. 사용자가 직접 첫 apply를 한다 (학습 흐름)
- bootstrap local state를 잃어버렸을 때의 대비책 검토

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 기존 리소스 확인 (읽기 전용 `aws` 조회) | ✅ 같은 이름의 버킷, ECR 저장소, OIDC 공급자 없음 → 충돌이나 import 필요 없음 |
| 파일 구성 | ✅ `main.tf`(locals, caller identity) / `state_bucket.tf` / `ecr.tf` / `github_oidc.tf` 로 관심사별 분리 |
| S3 state 버킷 | ✅ `awsproject-tfstate-<account_id>`, versioning, SSE-S3, public access block 4종, BucketOwnerEnforced, TLS 강제 버킷 정책, 이전 버전 정리 lifecycle, `prevent_destroy` |
| ECR 5개 | ✅ `retail-store-sample-{ui,catalog,cart,orders,checkout}`, scan on push, `IMMUTABLE`, 최근 10개 유지 lifecycle |
| GitHub OIDC | ✅ 공급자 1개 + 역할 `retail-github-actions`, `aud = sts.amazonaws.com`, `sub`는 레포 × 브랜치(기본 `main`)로 제한, ECR push 최소 권한 |
| outputs | ✅ `state_bucket`, `ecr_repository_urls`(map), `github_actions_role_arn` |
| 입력 검증 | ✅ `github_repos` 형식 검사(와일드카드 금지), 빈 목록이면 plan에서 precondition 에러 |
| tflint 설정 | ✅ `.tflint.hcl` 추가 (terraform recommended + aws ruleset 0.50.0) |

검증 결과:
```text
$ terraform fmt -recursive          # 변경 없음
$ terraform init -backend=false && terraform validate
Success! The configuration is valid.
$ tflint --init && tflint
Installed "aws" (source: github.com/terraform-linters/tflint-ruleset-aws, version: 0.50.0)
# 경고 없음 (exit 0)
```

### 고른 버전과 이유
| 대상 | 버전 | 이유 |
|---|---|---|
| AWS provider | `~> 6.0` (lock: `6.75.0`) | 계약 §5. 2026-12-23 기준 Registry 최신이 6.75.0이고 lock 파일도 이미 같은 버전이라 그대로 둠 |
| Terraform | `>= 1.10` (로컬 1.15.1) | 계약 §5 |
| 커뮤니티 모듈 | 사용 안 함 | bootstrap은 리소스가 20개 정도로 작고, 처음 보는 사용자가 S3/ECR/IAM 리소스 하나하나를 직접 읽는 편이 학습에 낫다 |
| tflint-ruleset-aws | `0.50.0` | GitHub 최신 릴리스 (2026-10-23) |

### 판단한 것
- **ECR 태그 불변성 `IMMUTABLE`**: Phase 3에서 GHA가 커밋 SHA로 태그를 달고 gitops의 태그를 바꾸는 흐름이다 (ADR-009). 같은 태그를 다른 이미지로 덮어쓸 수 있으면 Git에 적힌 버전과 실제 이미지가 어긋나 GitOps의 "Git이 진실" 전제가 깨지고, 롤백도 믿을 수 없게 된다. 대신 `latest` 같은 움직이는 태그는 쓸 수 없다 (쓰지 않는 것이 맞다). 꼭 필요해지면 `IMMUTABLE_WITH_EXCLUSION`으로 특정 태그만 예외를 둘 수 있다.
- **`prevent_destroy`는 state 버킷에만**: 버킷이 사라지면 모든 레이어의 상태를 잃는다. ECR은 `force_delete = false`라 이미지가 있으면 삭제 자체가 실패하므로 이중 보호까지는 하지 않았다.
- **SSE-S3(AES256)**: KMS 키는 월 $1 + 요청 비용이 붙는다. 학습 프로젝트에서 키 정책까지 다룰 이점이 적어 SSE-S3로 충분하다고 판단.
- **이전 버전 정리**: 버전 관리를 켜면 apply마다 버전이 쌓인다. 최근 10개는 기간과 상관없이 남기고 그 이상은 90일 뒤 지운다.
- **OIDC `sub` 좁히기**: 지시는 `repo:<owner/repo>:*` 수준이었지만, `*`이면 그 레포의 아무 브랜치(협업자가 만든 실험 브랜치, 같은 레포 안의 PR 브랜치 포함)에서 돈 워크플로도 역할을 맡을 수 있다. 그래서 `var.github_oidc_sub_contexts`(기본 `["ref:refs/heads/main"]`)를 두고 `repo:<repo>:<context>`를 레포 × 컨텍스트 조합으로 만들었다. Phase 3에서 태그 릴리스나 GitHub Environment 승인을 쓰면 `ref:refs/tags/v*`, `environment:prod`를 추가하면 된다. 참고로 fork 레포에서 온 `pull_request` 이벤트는 기본적으로 OIDC 토큰을 받지 못한다.
- **더 좁힐 수 있는 방법(이번엔 안 함)**: `job_workflow_ref` 클레임으로 특정 워크플로 파일만 허용하거나, 레포별로 sub 클레임 형식을 커스터마이즈(`repository_id` 포함)해서 레포 이름 재사용 공격을 막을 수 있다. 앱 레포 하나만 push하는 지금 단계에서는 복잡도 대비 이점이 적다. → Phase 3(cicd)에서 재검토.
- **ECR 권한**: AWS 문서의 push 최소 권한(5개 액션 + `GetAuthorizationToken`)만 넣었다. buildx 캐시를 ECR에서 읽거나(`BatchGetImage`, `GetDownloadUrlForLayer`) 스캔 결과를 조회(`DescribeImageScanFindings`)하려면 cicd 단계에서 추가해야 한다.
- **thumbprint 생략**: GitHub OIDC는 AWS가 신뢰 CA로 직접 검증하므로 thumbprint가 필요 없다. provider 6.x에서 `thumbprint_list`는 선택 항목이다 (validate 통과로 확인).

### bootstrap local state 분실 대비 검토
| 방안 | 장점 | 단점 |
|---|---|---|
| **A. state 버킷으로 마이그레이션** (첫 apply 후 `backend "s3"` 추가 → `terraform init -migrate-state`, key `bootstrap/terraform.tfstate`) | 버전 관리·암호화·잠금(`use_lockfile`)을 다른 레이어와 똑같이 받는다. **2인 협업이라 팀원도 같은 state를 본다** (local이면 한 사람 노트북에만 있음). 노트북 분실·초기화에 안전 | 자기를 담는 버킷을 자기가 관리하는 닭-달걀 구조. 버킷을 지우려면 먼저 local로 되돌려야 한다 (`prevent_destroy`라 실제로 지울 일은 거의 없음). 첫 apply 뒤 한 단계가 더 생김 |
| B. local 유지 + 백업 (예: apply 후 state를 버킷에 `aws s3 cp`, 또는 비공개 저장소에 보관) | 구조가 단순하고 순환 의존이 없다 | 백업을 사람이 기억해야 해서 빠뜨리기 쉽다. 두 사람이 각자 apply하면 state가 갈라진다. state에 계정 ID 등이 있어 Git 백업은 불가 |
| C. local 유지, 분실 시 `import`로 복구 | 추가 작업 없음 | 리소스 20개를 하나하나 import해야 한다. Terraform 1.5+의 `import` 블록으로 쉬워졌지만 런북이 필요 |

**추천: A.** 협업 환경에서 state가 한 사람 PC에만 있는 것이 가장 큰 위험이다. 백엔드 변경이라 코드에는 반영하지 않았다 (사용자가 첫 apply를 local로 직접 해 보는 흐름 유지). 적용 순서 제안:
1. `make bootstrap` (local state로 첫 apply)
2. `versions.tf`에 `backend "s3" {}` 추가 → `terraform init -migrate-state -backend-config=../backend.hcl -backend-config="key=bootstrap/terraform.tfstate"` → 질문에 `yes`
3. local `terraform.tfstate` 삭제, Makefile의 `bootstrap` 타깃을 `init-%`처럼 backend-config를 주도록 변경 (Makefile은 메인 담당)
4. 분실 대비로 C의 import 절차(`import` 블록 예시)도 런북에 남긴다

## 📚 배운 것 (개념 후보)
- **OIDC 페더레이션 신뢰 정책**: GitHub가 워크플로마다 서명한 JWT를 발급하고, AWS STS가 `AssumeRoleWithWebIdentity`로 검증한 뒤 임시 자격 증명을 준다. 신뢰 정책의 `aud`는 "누구를 위한 토큰인가", `sub`는 "어느 레포·브랜치에서 왔나"를 확인한다. `sub` 조건이 없으면 GitHub 전체가 내 역할을 맡을 수 있다.
- **신뢰 정책 vs 권한 정책**: 신뢰 정책은 "누가 역할을 맡을 수 있나", 권한 정책은 "맡은 뒤 무엇을 할 수 있나". 둘 다 좁혀야 최소 권한이다.
- **S3 backend와 state 잠금**: Terraform 1.10부터 `use_lockfile = true`로 S3 조건부 쓰기를 이용해 잠금을 건다. DynamoDB 락 테이블이 필요 없어졌다.
- **state 버킷 보호 4종**: versioning(복구), SSE(저장 시 암호화), public access block(공개 차단), `aws:SecureTransport` Deny(전송 중 암호화). state에는 비밀번호가 평문으로 들어간다는 점이 핵심 이유.
- **ECR lifecycle 정책과 태그 불변성**: lifecycle은 `rulePriority` 순서로 평가하고 `imageCountMoreThan`으로 개수 기준 정리를 한다. 불변 태그는 GitOps에서 "태그 = 특정 이미지 다이제스트"를 보장한다.
- **`prevent_destroy`와 `precondition`**: lifecycle 블록으로 지우면 안 되는 리소스를 plan 단계에서 막고, 잘못된 입력을 apply 전에 에러로 만든다.

## 🚨 문제와 해결
- 없음. 다만 확인이 필요한 점:
  - **멀티 아키텍처/attestation 이미지와 lifecycle**: `docker buildx`는 기본으로 provenance attestation을 붙여 단일 아키텍처여도 이미지 인덱스를 만든다. 인덱스가 참조하는 하위 매니페스트는 태그가 없어서, `tagStatus = any` 개수 규칙이 이를 별개 이미지로 세는지 Phase 3에서 확인해야 한다. 노드가 Graviton뿐이라 arm64 단일 빌드 + `provenance: false`로 단순하게 가는 방법도 있다. → cicd에 전달.

## 💰 리소스 상태와 비용
- 이번 작업에서 만든 리소스 없음 (apply 안 함)
- apply 후 예상: S3 state 수 MB(사실상 $0), ECR은 이미지를 올리기 전까지 $0, 이후 GB당 월 $0.10 (저장소 5개 × 10개 유지). IAM/OIDC는 무료. 상시 유지 비용 $1 미만 (docs/03-cost-guardrails.md와 일치)

## ⏭ 다음 할 일
- [ ] 사용자: `terraform.tfvars` 만들고 `make bootstrap` (첫 apply)
- [ ] 메인: bootstrap state 마이그레이션(A안) 결정, Makefile `bootstrap` 타깃 조정
- [ ] Wave 다음 단계: 10-network, 20-eks
- [ ] cicd(Phase 3): sub 컨텍스트 추가 여부, 추가 ECR 권한, lifecycle과 이미지 인덱스 확인
