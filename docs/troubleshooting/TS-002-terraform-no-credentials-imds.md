---
title: "TS-002-terraform-no-credentials-imds"
type: troubleshooting
status: resolved   # open | resolved | workaround
phase: 0
tags:
  - troubleshooting
  - terraform
  - aws-credentials
date: 2026-12-23
---

# TS-002 · terraform plan: "No valid credential sources found" (EC2 IMDS)

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-23 |
| 단계 | Phase 0 · bootstrap 첫 plan |
| 영향 | `terraform plan` 실패 |
| 소요 시간 | 약 5분 |
| 관련 작업 일지 | [2026-12-23-infra-core-bootstrap](../worklog/2026-12-23-infra-core-bootstrap.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: 별도 터미널에서 `terraform/bootstrap`의 `terraform plan -out=tfplan` 실행
- 기대한 결과: `Plan: 20 to add, 0 to change, 0 to destroy.`
- 실제 결과:

```text
Planning failed. Terraform encountered an error while generating this plan.

╷
│ Error: No valid credential sources found
│
│   with provider["registry.terraform.io/hashicorp/aws"],
│   on versions.tf line 14, in provider "aws":
│   14: provider "aws" {
│
│ Please see https://registry.terraform.io/providers/hashicorp/aws
│ for more information about providing credentials.
│
│ Error: failed to refresh cached credentials, no EC2 IMDS role found, operation error ec2imds: GetMetadata, request canceled, context
│ deadline exceeded
│
╵
```

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | 그 터미널에 `AWS_PROFILE`이 없다 (`~/.zshrc` 수정 전에 연 터미널) | `echo $AWS_PROFILE` → `source ~/.zshrc` 후 plan 재실행 | ✅ plan 성공 (20 to add) |
| 2 | SSO 세션(8시간)이 만료됐다 | `aws sts get-caller-identity` | ❌ 해당 없음 (프로필을 잡자 바로 성공) |

**근본 원인**: AWS SDK의 자격 증명 탐색 순서(환경 변수 → 프로필 → credentials 파일 → EC2 IMDS)에서 아무것도 찾지 못해 마지막 단계인 IMDS까지 내려갔다. 노트북은 EC2가 아니므로 IMDS 요청이 시간 초과로 실패했다.

## ✅ 해결
- `source ~/.zshrc` (또는 `export AWS_PROFILE=awsproject`) → 필요하면 `aws sso login` → plan 재실행

## 🛡 재발 방지
- Makefile에 `export AWS_PROFILE ?= awsproject`가 있어서 `make` 경유 실행은 안전하다. terraform을 직접 실행할 때는 프로필이 잡혀 있는지 먼저 확인한다

## 📚 배운 점
- 에러 메시지의 `EC2 IMDS`는 "EC2 문제"가 아니라 "자격 증명을 끝까지 못 찾았다"는 신호다
