---
title: "2026-12-30-chart-fork"
type: worklog
phase: 2
author: snowkwon
tags:
  - worklog
  - helm
  - zero-downtime
date: 2026-12-30
---

# 2026-12-30 · 서비스 차트 fork: preStop·grace·rollout 전략 (TS-007, ADR-016)

## 🎯 목표
- 리허설 FAIL(오류 41건, 모두 파드 종료 1~3초 안)의 원인인 차트 한계를 고친다
- 함께: TS-008(Layer 태그), TS-009(LBC 인증서 drift)

## 🛠 한 일
| 단계 | 내용 |
|---|---|
| 1. 원본 커밋 | `helm pull oci://public.ecr.aws/aws-containers/retail-store-sample-<svc>-chart --version 1.6.3 --untar` × 5 → 수정 없이 커밋 (`0bfba18`) |
| 2. 패치 | `templates/deployment.yaml`이 `strategy`, `terminationGracePeriodSeconds`, 컨테이너 `lifecycle`을 values로 받게. 표시는 Helm 템플릿 주석 `{{- /* [awsproject patch] */}}` (YAML 주석은 렌더링 결과에 섞여서 바꿨다) |
| 3. 값 | `common.yaml`: preStop `sleep 15s`, grace 45, `maxUnavailable: 0` / `maxSurge: 1`. ui ALB deregistration delay 30 → 45 |
| 4. 소스 전환 | retail ApplicationSet이 public OCI 대신 `gitops/charts/retail-store-sample-<chart>-chart` |
| 5. TS-008 | 4개 레이어 `Layer = basename(path.cwd)` → 문자열 고정 |
| 6. TS-009 | LBC ApplicationSet `ignoreDifferences`(Secret `/data`, webhook `caBundle`) + `RespectIgnoreDifferences=true` |
| 7. 리뷰 | reviewer 차단 0. 권장 반영: 노드 여유 자원 사전 점검(런북 2-6b), 런북 §0·§12·§13 갱신, deregistration 45, 문서 출처 정정, `chartVersion` 제거 |

## ✅ 검증
```text
# 기본값 렌더링: upstream OCI 1.6.3 vs fork (orders는 랜덤 기본 비밀번호 한 줄 제외)
ui/catalog/cart/orders/checkout: identical

# 우리 values 렌더링 (서비스 5개 모두)
strategy={maxSurge:1, maxUnavailable:0} grace=45 preStop={sleep:{seconds:15}} replicas=2
```
- reviewer: main의 values + OCI와 새 values + fork의 렌더링 diff가 **의도한 3개 필드뿐**임을 확인
- `terraform validate`·`tflint` 4개 레이어 통과. `Layer` 고정값은 `make`(폴더 안 실행) 때와 같아 기존 리소스 diff 없음

## 🔢 시간 값을 고른 근거
- preStop 15초: 리허설 실측으로 파드 Killing → ALB draining이 약 2초. kube-proxy 전파도 수 초 → 여유 있게 15초
- grace 45초 = preStop 15 + Spring graceful 단계당 기본 30. catalog(Go 5초), checkout(Node 즉시)은 그 안
- deregistration 45초 = 파드 최대 수명. Spot 회수 통지 2분 안에 끝난다
- `maxUnavailable: 0`: 리허설 `rollout restart` 때 upstream 고정값 1로 ui가 23초간 1개였다

## 📚 배운 것
- **이미지 태그 기본값이 `.Chart.Version`인 차트는 버전 문자열을 바꾸면 안 된다**: 처음에 `1.6.3-awsproject.1`로 바꿨다가 없는 이미지 태그를 받을 뻔했다
- **fork는 "원본 커밋 → 최소 패치 → 기본값 렌더링 동일성 증명"** 순서로 하면 검토와 upstream 추적이 쉽다
- **Kubernetes 내장 preStop `sleep` 액션**: 이미지에 `sleep` 바이너리가 없어도 된다 (PodLifecycleSleepAction, 1.34 GA로 알고 있음 — 재구축 후 `kubectl explain`으로 확인)
- **`RespectIgnoreDifferences`**: `ignoreDifferences`만 쓰면 비교만 무시하고 sync 때는 덮어쓴다. 둘을 같이 써야 Helm `genCA`처럼 렌더링마다 바뀌는 값을 살아 있는 값으로 유지한다
- **`maxUnavailable: 0`의 대가**: 오토스케일러가 없으면 surge 파드 자리가 있어야 롤아웃이 진행된다 → 사전 점검에 노드 여유 자원 추가

## ⏭ 다음 할 일
- [ ] PR → 병합
- [ ] 리허설 재측정 (k6 리포트로 판정, 백엔드 종료 시각 500 따로 집계)
- [ ] 5xx 0건이면 D단계 (1.36 → 1.37)
