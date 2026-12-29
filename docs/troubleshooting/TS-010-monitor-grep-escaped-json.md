---
title: "TS-010-monitor-grep-escaped-json"
type: troubleshooting
status: resolved
phase: 2
tags:
  - troubleshooting
  - loadtest
  - tooling
date: 2026-12-29
---

# TS-010 · 리허설 실시간 감시가 k6 오류를 하나도 못 잡음 (이스케이프된 JSON)

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-29 (Phase 2 리허설) |
| 영향 | 리허설 내내 "k6 오류 0건"으로 잘못 안내. 실제로는 41건 (k6 최종 리포트로 확인) |

## 🚨 문제 상황
메인 세션의 감시 스크립트가 `grep -E '"status":(5[0-9][0-9]|0)[,}]'`로 console 로그를 셌는데 계속 0. k6 리포트는 5xx 29 + 연결 오류 12.

## 🔍 원인
k6 console 로그는 `msg="{\"t\":...,\"status\":502,...}"`처럼 **따옴표가 이스케이프**되어 있다. 패턴 `"status":`는 `\"status\":`와 맞지 않는다. 실제 로그 한 줄을 먼저 보고 패턴을 만들지 않았다.

## ✅ 해결
- 판정은 k6가 직접 집계한 리포트(`*-report.md`, `*-summary.json`)를 기준으로 한다
- 오류 분석은 JSON을 파싱해서 한다 (`docs/assets/phase2/rehearsal-20261229/error-timeline.txt` 생성 방법)

## 🛡 재발 방지
- 실시간 감시는 **패턴이 실제로 한 번 맞는지 먼저 확인**한다 (알려진 오류 줄이나 smoke의 정상 줄로 테스트)
- 다음 리허설에서는 k6 실시간 지표(`http_5xx` 카운터)를 감시하거나 파싱 방식으로 바꾼다

## 📚 배운 점
- **"0건"은 측정 도구가 맞을 때만 의미가 있다** (TS-005의 "테스트 데이터는 실제와 같게"와 같은 교훈)
