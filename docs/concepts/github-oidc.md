---
title: "github-oidc"
type: concept
phase: 0
tags:
  - concept
  - github-oidc
  - iam
  - cicd
updated: 2026-12-23
---

# GitHub Actions OIDC로 AWS 역할 맡기

> 한 줄: **GitHub이 워크플로마다 "어느 레포, 어느 브랜치에서 왔는지" 적힌 서명 토큰을 발급하고, AWS는 그 토큰을 검증해 임시 자격 증명을 준다. 저장된 AWS 키가 없다.**
> 관련: [ADR-009](../02-decision-log.md#adr-009) · [infra-core bootstrap 일지](../worklog/2026-12-23-infra-core-bootstrap.md) · [Phase 0 학습 가이드 5](../study/phase0-study-guide.md#5-github-oidc) · 비슷한 원리: [pod-identity-vs-irsa](pod-identity-vs-irsa.md)

## 왜 필요한가
- CI가 ECR에 이미지를 올리려면 AWS 권한이 필요하다.
- 액세스 키를 GitHub Secrets에 넣으면 키가 **영구적**이다. 유출되면 언제 어디서든 쓰이고, 사람이 교체해야 한다.
- OIDC는 실행할 때마다 새 토큰, 짧은 임시 키. 레포에 저장할 비밀이 없다.

## 핵심
### 용어
| 용어 | 뜻 |
|---|---|
| OIDC | "이 사람(또는 워크플로)이 누구인지" 증명하는 표준. 결과물은 서명된 JWT 토큰 |
| OIDC 공급자 (IAM) | "이 발급자(`token.actions.githubusercontent.com`)의 토큰을 믿는다"는 AWS 쪽 등록. 계정당 URL 하나 |
| 클레임 | 토큰 안의 항목. `aud`(대상), `sub`(주체) 등 |
| `AssumeRoleWithWebIdentity` | 외부 토큰을 내고 역할을 맡는 STS API |

### 두 정책
| | 신뢰 정책 | 권한 정책 |
|---|---|---|
| 질문 | 누가 역할을 맡나 | 맡은 뒤 무엇을 하나 |
| 우리 값 | Federated = GitHub 공급자, `aud = sts.amazonaws.com`, `sub = repo:<repo>:ref:refs/heads/main` | ECR push 5개 액션(저장소 5개) + `GetAuthorizationToken`(`*`) |

### `sub` 형식 (워크플로가 어떻게 실행됐느냐에 따라 다르다)
| 상황 | sub |
|---|---|
| 브랜치 push | `repo:<owner>/<repo>:ref:refs/heads/<branch>` |
| 태그 push | `repo:<owner>/<repo>:ref:refs/tags/<tag>` |
| Environment를 쓰는 job | `repo:<owner>/<repo>:environment:<name>` |
| pull_request | `repo:<owner>/<repo>:pull_request` |

- 그래서 우리 변수는 "레포 × 컨텍스트" 조합이다: `setproduct(var.github_repos, var.github_oidc_sub_contexts)`.

## 이 프로젝트에서 어디에 썼나
- `terraform/bootstrap/github_oidc.tf`: 공급자, 신뢰 정책, 역할 `retail-github-actions`, 인라인 권한 정책 `ecr-push`
- `terraform/bootstrap/variables.tf`: `github_repos`(owner/repo 형식, 와일드카드 금지), `github_oidc_sub_contexts`(기본 main, `*` 금지)
- `terraform/bootstrap/terraform.tfvars.example`: `snowkwon420/awsproject`, `snowkwon420/retail-store-sample-app`
- 쓰는 곳: Phase 3 워크플로의 `aws-actions/configure-aws-credentials`의 `role-to-assume` (output `github_actions_role_arn`). **아직 실제 워크플로로 써 보지 않았다.**
- thumbprint 생략: AWS가 GitHub OIDC를 신뢰 CA로 직접 검증한다.

## 흔한 오해
- **"`aud`가 있으니 안전하다"** → `aud`는 모든 GitHub 워크플로 토큰에 같다. 레포·브랜치를 가르는 것은 `sub`다.
- **"`repo:me/app:*`면 내 레포만이니 충분하다"** → 그 레포의 모든 브랜치가 맡을 수 있다. 우리는 main으로 좁혔다.
- **"fork에서 온 PR이 내 역할을 맡을 수 있다"** → fork에서 온 `pull_request` 이벤트는 기본적으로 OIDC 토큰을 받지 못한다 (infra-core 일지). 그래도 sub를 좁혀 두는 것이 기본이다.
- **"main만 허용했으니 끝"** → main에 병합된 워크플로는 누구든 역할을 쓴다. main 보호(PR + 리뷰)가 함께 있어야 의미가 있다. 더 좁히려면 `job_workflow_ref`, `repository_id` 기반 sub → Phase 3에서 검토.

## 스스로 설명해 보기
- 태그 `v1.0.0` push로 배포하도록 바꾸면 tfvars에 무엇을 추가해야 하나?
- 확인 명령: `aws iam get-role --role-name retail-github-actions --query 'Role.AssumeRolePolicyDocument'`
