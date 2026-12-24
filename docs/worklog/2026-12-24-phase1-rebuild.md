---
title: "2026-12-24-phase1-rebuild"
type: worklog
phase: 1
author: snowkwon
tags:
  - worklog
  - eks
  - reproducibility
date: 2026-12-24
---

# 2026-12-24 · Phase 1 완료: 지우고 다시 만들기 (완료 기준 8번)

## 🎯 목표
- `make down` 후 `make up` 한 번으로 30분 안에 주문 가능한 상태까지 복구

## 🛠 한 일
| 단계 | 결과 |
|---|---|
| `make down` | TS-006으로 한 번 멈춤 → 해결 → 과금 리소스 0 확인 |
| `make up` | 수동 개입 없이 완료. ApplicationSet 에러 없이 Application 11개 Synced/Healthy (TS-005 수정이 처음부터 동작) |
| 시간 | **`make up-timed` 28분 23초** (같은 날 두 번째 재구축, 사람 개입 없이 측정). 첫 재구축은 리소스 생성 시각 기준 약 28분 (NAT 06:21:43 → ALB/ui Ready 06:46~06:48). 수동 측정은 42분이지만 대기 명령을 늦게 실행한 빈 시간이 포함됨 |
| E2E | 새 ALB 주소로 주문 완료, orders DB 1건, RabbitMQ 메시지 1건 |
| 개선 | `make up-timed` / `make wait-ready` 추가: 다음 재구축은 사람 개입 없이 정확히 측정 |

증빙: [e2e-check.txt](../assets/phase1/e2e-check.txt)

## 📚 배운 것
- **재현성은 "숨은 수동 작업이 없다"는 증거다**: TS-005를 고칠 때 ArgoCD refresh를 손으로 요청했는데, 처음부터 다시 만들어도 Git만으로 다 올라왔다.
- **측정 방법이 결과를 바꾼다**: 사람이 중간에 명령을 실행하면 빈 시간이 섞인다. 측정은 자동화하고, 방법을 함께 기록한다.
- **병목은 EKS 컨트롤 플레인(약 15분)과 RDS 첫 백업 대기**다. 30분 기준에 여유가 2분 정도라, 더 줄이려면 30-data를 20-eks와 병렬로 올리는 방법이 있다 (30-data는 eks의 node SG가 필요해 지금 구조로는 순차).
- **ALB 주소는 재구축마다 바뀐다**: 도메인과 Route53 별칭을 쓰면 고정할 수 있다 (선택 과제).

## 🚨 문제와 해결
- [TS-006](../troubleshooting/TS-006-kps-prometheus-finalizer-stuck.md): make down 중 Prometheus CR finalizer → Makefile 순서 보강 (다음 make down에서 검증)

## 💰 리소스 상태와 비용
- 재구축 후 가동 중 (약 $0.35/h)

## ⏭ 다음 할 일
- [ ] `make down`으로 TS-006 수정 검증
- [ ] SQS 전환 (ADR-015 후보): orders 코드가 `sqs` provider를 지원함을 확인. Wave 1 비교에서 놓친 선택지. Phase 2 전에 처리
- [ ] Phase 2 / Phase 3 시작
