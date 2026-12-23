---
title: "TS-draft-platform-gitops-pdb-min-max-both"
type: troubleshooting
status: resolved
phase: 1
tags:
  - troubleshooting
  - eks
  - helm
date: 2026-12-23
---

# TS-draft · upstream 차트에 maxUnavailable만 넣었더니 PDB에 minAvailable까지 같이 렌더링됨

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-23 |
| 단계 | Phase 1 · gitops/apps/values (retail-store-sample-*-chart 1.6.3) |
| 영향 | 그대로 배포했다면 PDB 생성이 API에서 거부되어 서비스 Application 5개가 모두 Sync 실패 (클러스터 전, `helm template` 단계에서 발견) |
| 소요 시간 | 10분 |
| 관련 작업 일지 | [2026-12-23-platform-gitops-platform](../worklog/2026-12-23-platform-gitops-platform.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: 설계 §6의 "PDB maxUnavailable 1"을 values에 넣고 `helm template`으로 렌더링 확인
- 기대한 결과: PDB에 `maxUnavailable: 1`만 있음
- 실제 결과: 두 필드가 함께 나옴

```text
$ helm template ui retail-store-sample-ui-chart --set podDisruptionBudget.enabled=true | grep -E "minAvailable|maxUnavailable"
  minAvailable: 2
  maxUnavailable: 1
```

Kubernetes는 PDB에 `minAvailable`과 `maxUnavailable`을 함께 쓰는 것을 허용하지 않는다 (`spec: Invalid value: ... minAvailable and maxUnavailable cannot be both set`).

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | 내 values 키 이름이 틀렸다 | 차트 `values.yaml`과 `templates/pdb.yaml` 읽기 | ❌ 키는 맞음 (`podDisruptionBudget.maxUnavailable`) |
| 2 | 차트 기본값에 minAvailable이 들어 있고, 템플릿이 두 값을 각각 `if`로 출력한다 | `templates/pdb.yaml` | ✅ 맞음 |

차트 기본값:
```yaml
podDisruptionBudget:
  enabled: false
  minAvailable: 2
  maxUnavailable: 1
```
템플릿은 `{{- if .Values.podDisruptionBudget.minAvailable }}`, `{{- if ...maxUnavailable }}`를 따로 검사한다. 그래서 `enabled: true`만 켜면 **차트 기본 minAvailable 2가 같이 살아 있다.**

**근본 원인**: Helm values는 사용자 값이 차트 기본값 위에 "합쳐진다". 내가 쓰지 않은 키는 기본값이 그대로 남는다. 게다가 replicas 2 + minAvailable 2였다면 거부되지 않더라도 drain이 영원히 막혔을 것이다 (설계 §6이 경고한 상황).

## ✅ 해결
- `gitops/apps/values/common.yaml`에서 키를 `null`로 지운다. Helm은 사용자 values의 `null`을 "기본값의 이 키를 삭제"로 처리한다.

```yaml
podDisruptionBudget:
  enabled: true
  maxUnavailable: 1
  minAvailable: null
```

- 해결 확인: `-f common.yaml -f <svc>.yaml`로 5개 차트를 렌더링해 PDB에 `maxUnavailable: 1`만 남는 것을 확인 (ArgoCD도 valueFiles를 같은 방식으로 `helm template`에 넘긴다)

## 🛡 재발 방지
- upstream 차트의 기능을 켤 때는 values 키만 보지 말고 `templates/`에서 그 값이 어떻게 쓰이는지 같이 본다
- values를 바꾸면 커밋 전에 `helm template`으로 렌더링 결과를 확인한다 (작업 일지에 명령 기록)

## 📚 배운 점
- Helm values 병합에서 "덮어쓰기"와 "삭제"는 다르다. 삭제는 `null`
- PDB는 둘 중 하나만. Phase 2 drain을 생각하면 replicas 2에는 `maxUnavailable: 1`이 맞다
