---
title: "TS-005-appset-haskey-map-string-string"
type: troubleshooting
status: resolved   # open | resolved | workaround
phase: 1
tags:
  - troubleshooting
  - argocd
  - gitops
date: 2026-12-24
---

# TS-005 · retail ApplicationSet이 앱을 하나도 만들지 않음 (hasKey 타입 에러)

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-24 |
| 단계 | Phase 1 · Wave 2 · 40-platform apply 직후 첫 ArgoCD 동기화 |
| 영향 | 서비스 5개(ui, catalog, carts, orders, checkout) Application이 생성되지 않음. 플랫폼 앱(wave -2, -1)은 정상 |
| 소요 시간 | 약 10분 |
| 관련 작업 일지 | [2026-12-24-wave2-apply](../worklog/2026-12-24-wave2-apply.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: `make 40-platform` 후 `kubectl -n argocd get applications`로 동기화 상태를 지켜봄
- 기대한 결과: wave 0에서 서비스 Application 5개 생성
- 실제 결과: 플랫폼 앱만 Healthy, 서비스 앱이 없음. `root`는 Degraded로 보임

```text
$ kubectl -n argocd get applicationset retail -o jsonpath='{.status.conditions}'
ErrorOccurred=True RenderTemplateParamsError: failed to execute go template {{- if eq .svc "ui" }}
{{- if hasKey .metadata.annotations "ui_inbound_cidrs" }}
...
: template: base:2:23: executing "base" at <.metadata.annotations>: wrong type for value; expected map[string]interface {}; got map[string]string
ParametersGenerated=False ErrorOccurred: ...
```

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | 첫 설치라 아직 진행 중이다 (kps가 Degraded/Progressing을 오갔다) | kps 파드 상태, root 하위 리소스 | ❌ kps는 몇 초 뒤 Healthy. 그런데 서비스 앱은 계속 없음 |
| 2 | cluster secret의 label이 selector와 안 맞아 클러스터가 선택되지 않는다 | `kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster --show-labels` | ❌ `environment=dev` 있음 |
| 3 | ApplicationSet 템플릿 렌더링이 실패한다 | ApplicationSet `.status.conditions` | ✅ `hasKey`가 `map[string]string`을 받지 못함 |

**근본 원인**: sprig의 `hasKey`는 `map[string]interface{}`만 받는다. ArgoCD cluster generator가 넘기는 `.metadata.annotations`는 Kubernetes 객체 그대로 `map[string]string`이라 타입이 맞지 않는다. Wave 1에서 템플릿을 렌더링해 검증할 때는 테스트 데이터를 `map[string]interface{}`로 만들어서 이 차이가 드러나지 않았다.

## ✅ 해결
- `hasKey` 대신 `index` + `with`를 쓴다. Go template의 `index`는 없는 키에 빈 값을 돌려주므로 `missingkey=error`에 걸리지 않고, `with`는 빈 값이면 블록을 건너뛴다.

```yaml
{{- with index .metadata.annotations "ui_inbound_cidrs" }}
ingress:
  annotations:
    alb.ingress.kubernetes.io/inbound-cidrs: {{ . | quote }}
{{- end }}
```

- 검증: Go로 ArgoCD와 같은 타입(`map[string]string`, `missingkey=error`)을 만들어 세 경우를 렌더링 → 키 있음: 값 출력 / 키 없음: 빈 출력 / 필수 키 없음: `map has no entry for key` 에러 (필수 키 보호는 그대로)
- 해결 확인 방법: 병합 후 `kubectl -n argocd get applicationset retail -o jsonpath='{.status.conditions}'`에 에러가 없고, 서비스 Application 5개가 생김

## 🛡 재발 방지
- ApplicationSet 템플릿 테스트는 **실제와 같은 타입**(annotations/labels = `map[string]string`)으로 한다. 선택 키는 `index`(+ `with`/`default`)로 읽는다
- platform-gitops 에이전트 정의의 검증 항목에 반영할 것

## 📚 배운 점
- "렌더링 테스트를 통과했다"는 테스트 데이터가 실제와 같을 때만 의미가 있다
- ArgoCD에서 Application이 안 생기면 Application이 아니라 **ApplicationSet의 status.conditions**를 먼저 본다
