---
title: "aws-credentials-chain"
type: concept
phase: 0
tags:
  - concept
  - aws-credentials
  - terraform
updated: 2026-12-23
---

# AWS 자격 증명 탐색 순서 (credential provider chain)

> 한 줄: **AWS CLI, SDK, Terraform은 "신분증을 어디서 찾을지" 정해진 순서대로 뒤진다. 끝까지 못 찾으면 마지막으로 EC2 IMDS에 묻고, 그래서 노트북에서도 IMDS 에러가 난다.**
> 관련: [TS-002](../troubleshooting/TS-002-terraform-no-credentials-imds.md) · [ADR-012](../02-decision-log.md#adr-012) · [Phase 0 학습 가이드 2](../study/phase0-study-guide.md#2-자격-증명)

## 왜 필요한가
- 같은 노트북에서도 "어떤 신분증이 쓰였는지"가 터미널마다 다를 수 있다. 순서를 알아야 "왜 이 계정으로 붙었지?", "왜 못 찾지?"를 풀 수 있다.
- 코드에 키를 적지 않고, 실행 환경(노트북, CI, 파드)마다 알맞은 신분증을 자동으로 고르게 하는 장치다.

## 핵심
큰 흐름 (정확한 순서와 항목은 SDK·언어마다 조금씩 다르다):
```text
1. 코드에 직접 넣은 키 (우리는 안 씀)
2. 환경 변수  AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN
3. 프로필     AWS_PROFILE 이 가리키는 프로필, 없으면 "default"
              └ SSO(Identity Center), assume role, credential_process, ~/.aws/credentials 의 키
4. 웹 ID 토큰 (EKS IRSA, GitHub OIDC 등)  /  컨테이너 자격 증명 (ECS, EKS Pod Identity)
5. EC2 IMDS   http://169.254.169.254  ← EC2 인스턴스 역할
```
- **SSO 프로필의 동작**: `~/.aws/config`의 `[profile awsproject]`에는 키가 없다. `aws sso login`으로 받은 토큰(`~/.aws/sso/cache`)을 이용해 그때그때 역할의 임시 키를 받아 온다.
- **환경 변수가 이긴다**: 예전에 `export AWS_ACCESS_KEY_ID=...`를 해 둔 터미널이라면 `AWS_PROFILE`보다 그 키가 먼저 쓰인다 (다른 계정에 붙는 흔한 원인).

## 이 프로젝트에서 어디에 썼나
| 실행 환경 | 어느 단계에서 찾나 | 근거 |
|---|---|---|
| 내 노트북 terraform / aws | 3. 프로필 `awsproject` (SSO) | `Makefile` `export AWS_PROFILE ?= awsproject` |
| GitHub Actions (Phase 3 예정) | 4. 웹 ID 토큰 → 역할 `retail-github-actions` | `terraform/bootstrap/github_oidc.tf`, [github-oidc](github-oidc.md) |
| EKS 파드 (Phase 1 예정) | 4. 컨테이너 자격 증명 (Pod Identity) | [pod-identity-vs-irsa](pod-identity-vs-irsa.md) |

- TS-002: `AWS_PROFILE`이 없는 터미널 + `default` 프로필 없음 → 5단계까지 내려가 `no EC2 IMDS role found ... context deadline exceeded`.

## 흔한 오해
- **"IMDS 에러 = EC2 문제"** → 앞 단계에서 아무것도 못 찾았다는 뜻이다.
- **"세션이 만료돼서 그렇다"** → 그럴 수도 있지만 TS-002에서는 아니었다. 만료라면 보통 SSO 토큰 만료를 알리는 다른 메시지가 나온다 (확인 필요: 만료 시 정확한 문구를 실제로 보면 기록).
- **"`aws sts get-caller-identity`가 되면 terraform도 된다"** → 같은 터미널, 같은 환경 변수일 때만 그렇다. 다른 터미널이나 IDE 안 터미널은 환경이 다를 수 있다.

## 스스로 설명해 보기
- `AWS_PROFILE=awsproject`와 `AWS_ACCESS_KEY_ID`가 둘 다 있으면 어느 것이 쓰이나?
- 확인 명령: `aws configure list` (어디서 찾았는지 `Type`/`Location` 열을 본다)
