---
title: "2026-12-23-bootstrap-apply"
type: worklog
phase: 0
author: snowkwon
tags:
  - worklog
  - terraform
date: 2026-12-23
---

# 2026-12-23 · Phase 0-4: bootstrap 첫 apply와 state 이전

## 🎯 목표
- 처음으로 AWS 리소스 만들기 (state 버킷, ECR, GitHub OIDC 역할)
- bootstrap state를 노트북에서 S3로 옮기기

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 코드 작성 | ✅ infra-core 에이전트 ([작업 일지](2026-12-23-infra-core-bootstrap.md)), 메인 검토 |
| `terraform plan -out=tfplan` | ❌ 자격 증명 없음 → [TS-002](../troubleshooting/TS-002-terraform-no-credentials-imds.md) → ✅ `20 to add` |
| `terraform apply tfplan` | ✅ 20개 생성 (직접 실행) |
| 생성 결과 확인 (AWS CLI 조회) | ✅ S3 versioning·공개 차단 4종·AES256, ECR 5개 IMMUTABLE, OIDC sub = 레포 2개 main 브랜치 |
| `make backend` | ✅ `terraform/backend.hcl` (gitignore) |
| state 이전 | ✅ `terraform init -migrate-state` → `terraform plan` = `No changes.` → local state 삭제 (백업은 `~/bootstrap-tfstate-backup.json`) |

증빙: [bootstrap-output.txt](../assets/phase0/bootstrap-output.txt)

## 📚 배운 것
- **plan 파일로 apply하기**: `plan -out` → 검토 → `apply tfplan`. 검토한 내용 그대로만 적용되고 확인 질문이 없다. plan 파일에는 민감한 값이 들어갈 수 있어서 gitignore에 넣었다.
- **`-migrate-state`와 `-reconfigure`의 차이**: 전자는 기존 state를 새 backend로 복사하고, 후자는 기존 state를 무시한다. 옮길 때 `-reconfigure`를 쓰면 Terraform은 리소스가 없다고 보고 20개를 새로 만들려 한다.
- **옮긴 뒤 검증은 `plan`이 `No changes`인지로 한다**: 장부와 실제가 일치한다는 뜻이다.
- **S3 버킷 이름은 전 세계에서 유일**: 그래서 계정 ID를 붙였다.

## 🚨 문제와 해결
- [TS-002 terraform plan: No valid credential sources found](../troubleshooting/TS-002-terraform-no-credentials-imds.md)
- 관찰만 하고 원인은 확인하지 않은 것: S3로 옮긴 state의 lineage가 원본과 다르고 serial이 1부터 다시 시작했다. 관리 리소스 20개와 `No changes` 결과는 같아서 실제 문제는 없다.

## 💰 리소스 상태와 비용
- 상시 유지: S3 state 버킷, ECR 5개(비어 있음), IAM OIDC 공급자·역할 → 월 $1 미만

## ⏭ 다음 할 일
- [ ] Wave 1: 10-network, 20-eks, 30-data, 40-platform 코드 작성 (에이전트 3개 병렬)
- [ ] aws-mcp 재등록 (AWS_PROFILE 포함) 후 재시작
