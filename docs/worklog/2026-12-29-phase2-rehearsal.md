---
title: "2026-12-29-phase2-rehearsal"
type: worklog
phase: 2
author: snowkwon
tags:
  - worklog
  - eks
  - zero-downtime
date: 2026-12-29
---

# 2026-12-29 · Phase 2 C단계: 1.36 그대로 Blue/Green 노드 교체 리허설

## 🎯 목표
- 실제 업그레이드(D단계) 전에, 5xx 위험이 가장 큰 구간(노드 drain)을 같은 버전에서 먼저 측정한다
- TS-007(차트에 preStop 없음)의 실제 영향을 숫자로 확인한다

## 🛠 한 일
| 시각 (KST) | 단계 | 결과 |
|---|---|---|
| 21:2x | `make up-timed` | Application 11개 Healthy. ui 파드 readiness gate `<none>` (예상대로, TGB보다 먼저 생성) |
| 22:28 | §1 ui `rollout restart` | gate `1/1`, TG deregistration 30초, 헬스 체크 10초×2 확인 |
| 22:1x | §2 사전 점검 | Upgrade Insights 7개 PASSING, 1.37 기본 애드온 `None` 없음(kube-proxy만 변경), PDB ALLOWED=0 없음 → [precheck](../assets/phase2/rehearsal-20261229/precheck.txt) |
| 22:09 | (계획 밖) blue Spot rebalance | MNG가 대체 노드를 먼저 띄우고 옛 노드 교체 (k6 시작 전) |
| 22:34 / 22:34~44 | k6 smoke / baseline 10분 | smoke PASS(5xx 0, p95는 cold start로 2.2초) / baseline 3,195건 5xx 0, **p95 140ms** |
| 22:52 | k6 `rehearsal-bg` 시작 (5 VU, P95 기준 300ms) | |
| 22:57~23:00 | green 노드 그룹 추가 | plan에서 **TS-008**(Layer 태그) 발견 → 폴더 안에서 다시 plan `7 to add, 0 change` → apply |
| 23:03 | blue 전체 cordon, drain 1·2·3 | LBC 리더 노드를 마지막에 |
| 23:10~23:14 | **(계획 밖) green 2b Spot 회수** | rebalance → interruption. ui 파드 + LBC 리더가 있던 노드 |
| 23:12~23:15 | blue 노드 그룹 삭제 | `7 to destroy` |
| 23:18 | 실험: `rollout restart deploy/ui` | 차트 고정 `maxUnavailable: 1` 발견 |
| 23:21 | k6 종료 (Ctrl+C) | **FAIL: 5xx 29 + 타임아웃 12, 흐름 성공률 95.98%** |

증빙: [k6-report](../assets/phase2/rehearsal-20261229/k6-report.md), [baseline](../assets/phase2/rehearsal-20261229/k6-baseline-report.md), [error-timeline](../assets/phase2/rehearsal-20261229/error-timeline.txt), [events](../assets/phase2/rehearsal-20261229/events.log), [ALB 타깃 1초 기록](../assets/phase2/rehearsal-20261229/alb-target-health.log)

## 📏 결과와 판정
- 오류 41건이 **전부 파드 종료 1~3초 안에** 몰렸다 (ui 종료 → ALB 502, 백엔드 종료 → 앱 500, Spot/재시작 직후 타임아웃). 그 사이 구간은 0건
- ALB 타깃: draining 후 정확히 30초에 제거, 새 ui 파드는 시작 후 약 40~55초에 healthy → drain 때 ui가 1개로 버틴 시간 40~56초
- 런북 §12 판정: **"502가 ui 파드 종료 시각에 몰림" → fork 차트(preStop)를 D단계 전으로 당긴다** ([TS-007](../troubleshooting/TS-007-chart-no-prestop.md))

## 📚 배운 것
- **리허설은 실패해서 가치가 있었다.** 되돌릴 수 없는 컨트롤 플레인 변경 전에, 같은 버전에서 위험을 숫자로 확인했다.
- **시작 쪽(readiness gate, PDB)만으로는 부족하고 종료 쪽(preStop, grace)이 필요하다**: 새 파드가 준비될 때까지 기다리는 건 잘 동작했지만, 내려가는 파드로 가는 요청은 막지 못했다.
- **Spot은 리허설 중에도 실제로 회수된다**: 하루 사이 rebalance 2번, interruption 1번. MNG Capacity Rebalancing이 대체 노드를 먼저 띄운다. 측정에서는 events.log로 구분했다.
- **차트 기본값을 의심하라 (2번째)**: `maxUnavailable: 1` 고정. replicas 2에서 배포마다 절반이 먼저 내려간다.
- **측정 도구를 먼저 검증하라**: 실시간 감시 패턴이 이스케이프된 JSON과 맞지 않아 "0건"으로 잘못 안내했다 ([TS-010](../troubleshooting/TS-010-monitor-grep-escaped-json.md)). 판정은 k6 리포트로 한다.

## 🚨 문제와 해결
- [TS-007](../troubleshooting/TS-007-chart-no-prestop.md) 측정 결과 추가 (open → fork 차트로 해결 예정)
- [TS-008](../troubleshooting/TS-008-layer-tag-depends-on-cwd.md) `-chdir` plan에서 Layer 태그 변경 → blue 롤링 교체가 잡힘 (plan 검토로 차단)
- [TS-009](../troubleshooting/TS-009-lbc-webhook-cert-outofsync.md) LBC 앱 OutOfSync (웹훅 인증서)
- [TS-010](../troubleshooting/TS-010-monitor-grep-escaped-json.md) 실시간 감시 오류

## 💰 리소스 상태와 비용
- 가동 약 2시간 (약 $0.7), 끝나고 `make down`

## ⏭ 다음 할 일
- [ ] 차트 fork (5개 서비스): `preStop`, `terminationGracePeriodSeconds`, `strategy.rollingUpdate.maxUnavailable: 0` 등을 values로 받게 → gitops에서 fork 차트 사용
- [ ] TS-008: 레이어별 `Layer` 태그 고정 / TS-009: LBC `ignoreDifferences`
- [ ] 리허설 재측정 → 5xx 0건이면 D단계 (1.37)
