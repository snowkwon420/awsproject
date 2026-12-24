---
title: "TS-006-kps-prometheus-finalizer-stuck"
type: troubleshooting
status: resolved   # open | resolved | workaround
phase: 1
tags:
  - troubleshooting
  - argocd
  - prometheus
  - teardown
date: 2026-12-24
---

# TS-006 · make down: kube-prometheus-stack 앱 삭제가 끝나지 않음 (Prometheus CR finalizer)

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-24 |
| 단계 | Phase 1 · 첫 `make down` (`down-k8s`) |
| 영향 | `down-k8s`가 타임아웃으로 멈춤 → destroy 전에 중단 (과금 리소스 누수는 없음) |
| 소요 시간 | 약 15분 |
| 관련 작업 일지 | [2026-12-24-wave2-apply](../worklog/2026-12-24-wave2-apply.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: Phase 1 E2E 후 처음으로 `make down` 실행
- 기대한 결과: 플랫폼 앱 삭제 → LBC 삭제 → 레이어 destroy
- 실제 결과:

```text
kubectl -n argocd delete application external-secrets argo-rollouts kube-prometheus-stack --ignore-not-found --wait=true --timeout=10m
application.argoproj.io "external-secrets" deleted from argocd namespace
application.argoproj.io "argo-rollouts" deleted from argocd namespace
application.argoproj.io "kube-prometheus-stack" deleted from argocd namespace
error: timed out waiting for the condition on applications/kube-prometheus-stack
make: *** [down-k8s] Error 1
```

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | Prometheus PVC/EBS가 안 지워져 기다린다 | `kubectl get pv,pvc -A`, `aws ec2 describe-volumes` | ❌ PV·EBS 모두 이미 삭제됨 |
| 2 | 앱 하위 리소스 중 finalizer가 걸린 것이 있다 | monitoring 네임스페이스의 finalizer 있는 객체 조회 | ✅ `Prometheus/kube-prometheus-stack-prometheus` finalizer `monitoring.coreos.com/status-cleanup`, deletionTimestamp 있음 |
| 3 | 그 finalizer를 뗄 주체가 없다 | `kubectl -n monitoring get deploy` | ✅ prometheus-operator가 이미 삭제됨 |

ArgoCD 컨트롤러 로그: `2 objects remaining for deletion` 반복

**근본 원인**: Prometheus CR의 finalizer는 prometheus-operator가 정리 후 떼는 것인데, 같은 Application 안에서 operator Deployment가 CR보다 먼저 지워졌다. 주인이 사라진 finalizer는 영원히 남아 CR이 지워지지 않고, 그래서 Application의 resources-finalizer도 풀리지 않았다. **오퍼레이터와 그 CR을 같은 앱에 두고 한꺼번에 지울 때 생기는 전형적인 순서 문제**다.

## ✅ 해결
- 즉시 조치: 디스크가 이미 정리된 것을 확인한 뒤 finalizer를 직접 제거 → `make down` 재실행 (idempotent)

```bash
kubectl -n monitoring patch prometheus kube-prometheus-stack-prometheus --type=merge -p '{"metadata":{"finalizers":null}}'
make down
```

- 결과: `Destroy complete! Resources: 33 destroyed.` (10-network까지), 과금 리소스 감사 결과 0개

## 🛡 재발 방지
- `Makefile` `down-k8s`: kps 앱을 지우기 전에 ① kps Application 자동 동기화 끄기(selfHeal이 CR을 다시 만들지 않게) ② **operator가 살아 있을 때** `prometheus`, `alertmanager` CR 먼저 삭제
- ✅ 검증 (2026-12-24 두 번째 `make down`): 수동 개입 없이 끝까지 완료, 과금 리소스 0

## 📚 배운 점
- finalizer를 직접 지우는 것은 "주인이 할 정리"를 건너뛰는 것이다. 지우기 전에 그 정리(여기서는 PV/EBS)가 이미 끝났는지 확인한다
- "만들기"는 sync-wave로 순서를 정했지만 "지우기" 순서는 따로 설계해야 한다
- 이 문제는 실제로 지워 봐야만 드러난다 → Phase 1 완료 기준에 `make down && make up`이 있는 이유
