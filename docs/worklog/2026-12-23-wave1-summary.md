---
title: "2026-12-23-wave1-summary"
type: worklog
phase: 1
author: snowkwon
tags:
  - worklog
  - eks
  - ai-agents
date: 2026-12-23
---

# 2026-12-23 · Wave 1 정리: 코드 병렬 작성 → 리뷰 → PR 병합

## 🎯 목표
- 10-network, 20-eks, 30-data, 40-platform, gitops를 에이전트 3개가 동시에 작성
- 리뷰를 거쳐 PR로 병합 (아직 AWS 리소스는 만들지 않음)

## 🛠 한 일
| 단계 | 결과 |
|---|---|
| 병렬 작성 (worktree 3개) | infra-core, infra-data, platform-gitops — 상세는 각자 작업 일지 |
| 설계 변경 1 | 서울 RabbitMQ `mq.t3.micro` 주문 불가 → 클러스터 안 RabbitMQ (ADR-014, [TS-003](../troubleshooting/TS-003-mq-t3-micro-rabbitmq-unavailable.md)) |
| 설계 변경 2 | MySQL 8.0 표준 지원 종료 → 8.4 |
| 교차 리뷰 (reviewer) | 레이어 사이 연결 전부 일치. 차단 2건: carts 리전(B1), `make down` 순서(B2) |
| 리뷰 반영 | B1 carts ConfigMap으로 `AWS_REGION`, B2 Makefile `down-k8s`/`down-infra`, EKS `upgrade_policy STANDARD`, ui ALB 출발지 제한 옵션 |
| PR | [#1](https://github.com/snowkwon420/awsproject/pull/1) network-eks, [#2](https://github.com/snowkwon420/awsproject/pull/2) data, [#3](https://github.com/snowkwon420/awsproject/pull/3) platform-gitops → merge commit으로 병합 |

## 📚 배운 것
- **계약 문서가 있으면 병렬 작업이 된다**: 세 브랜치가 따로 만들어졌는데 outputs ↔ remote_state가 하나도 어긋나지 않았다.
- **설계 단계의 가정은 apply 전에 조회로 확인한다**: 사양(mq.t3.micro), 엔진 지원 기간(MySQL 8.0)이 설계 이후 바뀌어 있었다.
- **보안 기본값끼리 부딪칠 수 있다**: 노드 IMDS 차단(hop limit 1) + Pod Identity(리전 미주입) → carts가 리전을 못 찾음. 보안을 낮추지 않고 앱 쪽에서 해결했다.
- **지우는 순서도 설계 대상이다**: ALB는 LBC가 지워야 하므로 LBC는 마지막, finalizer가 리소스 정리를 기다리게 한다.

## 💰 리소스 상태와 비용
- 새로 만든 AWS 리소스 없음 (bootstrap만 상시)

## ⏭ 다음 할 일
- [ ] Wave 2: `make 10-network` → `20-eks` → `30-data` → `40-platform` (직접 실행), Phase 1 완료 기준 확인
