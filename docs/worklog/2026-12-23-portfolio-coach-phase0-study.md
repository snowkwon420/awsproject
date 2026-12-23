---
title: "2026-12-23-portfolio-coach-phase0-study"
type: worklog
phase: 0
author: portfolio-coach
tags:
  - worklog
  - study
date: 2026-12-23
---

# 2026-12-23 · Phase 0 개념 공부 자료 (portfolio-coach)

## 🎯 목표
- Wave 0 ~ Phase 0에서 실제로 한 일(계정 구조, SSO, bootstrap apply, state 이전)을 개념 공부 자료로 정리

## 🛠 한 일
| 파일 | 내용 |
|---|---|
| [study/phase0-study-guide.md](../study/phase0-study-guide.md) | 주제 7개: 계정 구조, 자격 증명, state, bootstrap 리소스, GitHub OIDC, 협업, 비용 |
| [study/phase0-quiz.md](../study/phase0-quiz.md) | 14문항 + 면접형 3문항 + 읽기 전용 실습 3개. Wave 0 퀴즈와 겹치지 않게 |
| [concepts/aws-account-structure.md](../concepts/aws-account-structure.md) | Organizations, Identity Center, 권한 세트 → `AWSReservedSSO_*` 역할 |
| [concepts/aws-credentials-chain.md](../concepts/aws-credentials-chain.md) | 자격 증명 탐색 순서, TS-002의 IMDS 에러 이유 |
| [concepts/github-oidc.md](../concepts/github-oidc.md) | 신뢰 정책 vs 권한 정책, `aud`/`sub`, sub 형식 |
| [study/interview.md](../study/interview.md) | G 섹션(Q18~Q24) 추가. 기존 내용은 그대로 |

## 🚨 확인 필요로 남긴 것
- GitHub `main` 보호의 관리자 우회(Bypassed rule violations) 메시지: 기록에 원문이 없다. 개념만 설명함
- 옮긴 bootstrap state의 lineage/serial 변화 원인 (bootstrap apply 일지에서 이미 미확인으로 기록)
- 20-eks `terraform.tfvars`에 실제로 `1.36`을 넣었는지 (예시 파일은 `1.xx`)
- lock 파일에 다른 플랫폼 해시가 없을 때 팀원 init에서 정확히 무슨 일이 생기는지
- 기존 [terraform-layers-and-backend](../concepts/terraform-layers-and-backend.md) 노트는 "bootstrap은 local state"라고 적혀 있다 (ADR-013 이전 내용). 기존 파일은 고치지 않는 규칙이라 메인 확인 필요

## ⏭ 다음 할 일
- [ ] 사용자: 학습 가이드 → 퀴즈 → 실습 1~3
- [ ] 메인: terraform-layers-and-backend 노트의 bootstrap state 위치 갱신 여부 결정
