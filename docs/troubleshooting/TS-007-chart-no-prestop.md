---
title: "TS-007-chart-no-prestop"
type: troubleshooting
status: workaround   # fork 차트로 반영, 리허설 재측정으로 확인 예정
phase: 2
tags:
  - troubleshooting
  - eks
  - alb
  - helm
date: 2026-12-29
---

# TS-007 · upstream 차트 1.6.3에 preStop·grace·liveness 값이 없어 종료 경쟁(502)을 values로 막을 수 없음

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-29 (설계 검토 중 발견, 클러스터 없음) |
| 단계 | Phase 2 · gitops/apps/values, upstream retail-store-sample-*-chart 1.6.3 |
| 영향 | 업그레이드 drain 중 ui·백엔드 파드가 끝날 때 몇 초 동안 502/500이 날 수 있다 → Phase 2 완료 기준(5xx 0건) 위협 |
| 소요 시간 | 약 1시간 (차트·소스 확인) |
| 관련 작업 일지 | [2026-12-29-reliability-phase2-prep](../worklog/2026-12-29-reliability-phase2-prep.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: 설계 §6 "Phase 2에서 preStop, terminationGracePeriodSeconds 보완"을 values로 넣으려고 차트 템플릿 확인
- 기대한 결과: `values.yaml`에 `lifecycle`, `terminationGracePeriodSeconds`, `livenessProbe`/`readinessProbe` 같은 키가 있다
- 실제 결과: 5개 차트 모두 해당 키가 없고 probe는 템플릿에 하드코딩

```text
$ grep -rn -e terminationGrace -e lifecycle -e preStop -e Probe -e probe /tmp/rel-charts
ui/retail-store-sample-ui-chart/templates/deployment.yaml:69:          readinessProbe:
catalog/retail-store-sample-catalog-chart/templates/deployment.yaml:58:          readinessProbe:
checkout/retail-store-sample-checkout-chart/templates/deployment.yaml:54:          readinessProbe:
cart/retail-store-sample-cart-chart/templates/deployment.yaml:57:          readinessProbe:
orders/retail-store-sample-orders-chart/templates/deployment.yaml:65:          readinessProbe:
```
(values.yaml에서는 한 줄도 나오지 않는다. 컨테이너에 env를 추가하는 키도 없다 — carts·orders는 그래서 service-extras ConfigMap을 쓴다)

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | 다른 이름의 키(예: `podSpec`, `extraContainerConfig`)로 열려 있다 | `helm pull ... --untar` 후 `templates/deployment.yaml` 전체 읽기 | ❌ `nodeSelector`, `affinity`, `tolerations`, `topologySpreadConstraints`, `podAnnotations`, `resources`만 values로 열려 있다 |
| 2 | 앱이 SIGTERM을 늦게 처리해서 preStop이 없어도 된다 | upstream v1.6.3 소스 (`application-prod.yml`, `main.go`, `main.ts`) | ❌ 반대. Spring Boot `server.shutdown=graceful`은 SIGTERM 즉시 **새 연결을 거부**하고 진행 중 요청만 마무리한다. Go는 `srv.Shutdown`(즉시 리스너 닫음), Node는 OTel 종료 후 `process.exit(0)` |
| 3 | pod readiness gate가 종료 경쟁도 막아 준다 | LBC readiness gate 문서 | ❌ gate는 **새 파드**가 ALB Healthy가 될 때까지 Ready를 늦춘다(롤아웃·PDB 보호). 끝나는 파드의 SIGTERM을 늦추지는 않는다 |
| 4 | deregistration delay를 늘리면 된다 | EKS Best Practices "Load balancing" | ❌ deregistration delay는 ALB가 **이미 draining으로 바꾼 뒤** 진행 중 요청을 기다리는 시간이다. LBC가 해제 API를 부르기 전 몇 초(경쟁 구간)는 덮지 못한다 |

**근본 원인**: 파드를 지우면 kubelet(SIGTERM)과 EndpointSlice → kube-proxy/LBC(트래픽 제거)가 **동시에** 시작된다. 트래픽 제거가 늦게 반영되는 몇 초 동안 앱은 이미 연결을 거부한다. 표준 해법은 `preStop`(sleep)으로 SIGTERM을 늦추는 것인데, 차트가 그 필드를 열어 두지 않았다.

## ✅ 대응 (현재: 측정 후 결정)
- 우회(kustomize post-render, ArgoCD CMP, mutating webhook로 preStop 주입)는 **하지 않는다**. 측정 전에 복잡도를 늘리지 않기 위해서다.
- values로 가능한 것은 반영: ui 네임스페이스 readiness gate, deregistration delay 30초(= grace), 헬스 체크 10초.
- C단계 리허설에서 **실제 5xx 건수와 "파드 종료 → ALB draining" 지연**을 잰다 (런북 §7-4).
- 5xx가 나오면: Phase 3 계획(fork 레포 차트)으로 values 추가를 앞당긴다. 권장값: `lifecycle.preStop.sleep.seconds: 10`(측정값으로 확정), `terminationGracePeriodSeconds: 30`, `SPRING_LIFECYCLE_TIMEOUT_PER_SHUTDOWN_PHASE=15s`, deregistration delay 30초 유지.

## 📏 C단계 리허설 측정 (2026-12-29, 1.36 그대로 blue → green)
k6 5 VU, 28.8분, 요청 8,971건 → **5xx 29건 + 연결 오류(타임아웃) 12건, 흐름 성공률 95.98% → FAIL**
([k6-report](../assets/phase2/rehearsal-20261229/k6-report.md), [error-timeline](../assets/phase2/rehearsal-20261229/error-timeline.txt), [events](../assets/phase2/rehearsal-20261229/events.log))

| 시각 (KST) | 이벤트 | 오류 |
|---|---|---|
| 23:03:09~11 | drain 1 (ui 파드 종료) | 502 ×6 (`server: awselb/2.0`) |
| 23:05:31 | drain 2 (ui 파드 종료) | 502 ×5 |
| 23:08:46 | drain 3 (ui 없음, carts·catalog·checkout 종료) | **500 ×1** (앱이 반환 → ui → 백엔드 호출 실패) |
| 23:12:56~58 | 계획 밖 Spot 회수 (green 2b, ui + LBC 리더) | 502 ×6 |
| 23:13:09~22 | Spot 회수 노드 정리 중 | 타임아웃 ×10 (catalog 단계, 10초) |
| 23:18:17~18, 44~45 | `rollout restart deploy/ui` (옛 파드 2개 순차 종료) | 502 ×11 |
| 23:18:56~59 | 재시작 직후 | 타임아웃 ×2 |

- **모든 오류가 파드 종료 1~3초 안에 몰린다.** 그 사이 구간은 0건 → 종료 경쟁이 실제로 일어났다
- 502는 ALB가 만든 응답(`awselb/2.0`): ui가 SIGTERM에 바로 내려가는데 ALB는 그 순간에도 요청·keep-alive 연결을 보낸다
- 500은 백엔드 종료 때 kube-proxy 엔드포인트 갱신 전의 같은 경쟁 → **preStop은 백엔드에도 필요**
- 타임아웃 원인은 **추정**(사라진 파드 IP로 연결 시도). fork 차트 후 재측정에서 확인
- 추가 발견: 차트 5개 모두 Deployment `strategy.rollingUpdate.maxUnavailable: 1`이 템플릿에 **고정** → replicas 2에서 배포 때 절반이 먼저 내려간다 (ui 재시작 때 약 23초 동안 ui 1개)

**결론 (런북 §12 판정)**: D단계 전에 차트를 fork해 서비스 5개에 `preStop`, `terminationGracePeriodSeconds`, `maxUnavailable: 0`을 넣고 리허설을 다시 잰다.

## 🔧 반영 (2026-12-30, ADR-016)
- `gitops/charts/`에 upstream 1.6.3을 원본 그대로 커밋 → `deployment.yaml`이 `strategy`·`terminationGracePeriodSeconds`·`lifecycle`을 values로 받게 패치 (기본값은 upstream과 같음, 렌더링 동일 확인)
- `common.yaml`: preStop `sleep 15s`(Kubernetes 내장 sleep 액션), grace 45초, `maxUnavailable: 0` / `maxSurge: 1`
- 남은 확인: 리허설 재측정에서 5xx 0건인지

## 🛡 재발 방지
- upstream 차트를 쓸 때 "values로 무엇을 바꿀 수 있는가"를 **도입 시점에** 표로 정리한다 (작업 일지 2026-12-29의 차트별 표).

## 📚 배운 점
- readiness gate(시작 쪽)와 preStop(종료 쪽)은 서로 다른 구간을 막는다. 둘 다 있어야 롤링·drain이 무중단이 된다.
- deregistration delay는 "draining이 시작된 뒤"의 시간이다. 그 앞의 전파 지연은 앱 쪽(preStop)에서 막아야 한다.
