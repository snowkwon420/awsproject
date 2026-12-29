---
title: "2026-12-29-reliability-phase2-prep"
type: worklog
phase: 2
author: reliability (agent)
tags:
  - worklog
  - eks
  - reliability
  - k6
date: 2026-12-29
---

# 2026-12-29 · Phase 2 A단계: 무중단 설정 조사, k6 시나리오, 업그레이드 런북

## 🎯 목표
- 클러스터 없이 무중단 패치 준비: values로 가능한 가용성 설정 반영, k6 시나리오, 런북, "무중단" 판정 기준

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| upstream 차트 1.6.3 5개 `helm pull --untar`, upstream 소스 v1.6.3 tarball 확인 | 차트별 가능/불가 표 (아래) |
| ui Ingress annotation: deregistration delay 30초, 헬스 체크 10초×2 | `gitops/apps/values/ui.yaml` ✅ |
| ui 네임스페이스 LBC pod readiness gate 라벨 | `gitops/apps/retail-appset.yaml` `syncPolicy.managedNamespaceMetadata` ✅ |

> `retail-appset.yaml` 수정은 reliability 정의 파일의 쓰기 범위(values) 밖이지만, **메인 지시서(readiness gate 반영 요청)에 따른 예외**다. 바꾼 곳은 `managedNamespaceMetadata` 한 블록뿐이다.

| k6 시나리오·래퍼·이벤트 기록 | `loadtest/scenario.js`, `run.sh`, `mark.sh`, `README.md` ✅ |
| 런북 | `docs/runbooks/eks-upgrade.md` ✅ |
| 제약 기록 | `docs/troubleshooting/TS-007-chart-no-prestop.md` |

### 차트 1.6.3: values로 바꿀 수 있나 (템플릿 직접 확인)
| 항목 | ui | catalog | carts(cart) | orders | checkout |
|---|---|---|---|---|---|
| `lifecycle.preStop` | ❌ | ❌ | ❌ | ❌ | ❌ |
| `terminationGracePeriodSeconds` | ❌ (기본 30) | ❌ | ❌ | ❌ | ❌ |
| readinessProbe | ❌ 하드코딩 `/actuator/health/readiness`, delay 10 | ❌ `/health` | ❌ `/actuator/health/readiness`, 10 | ❌ 같음 | ❌ `/health` |
| livenessProbe | ❌ 없음 | ❌ | ❌ | ❌ | ❌ |
| 컨테이너 env 추가 | ❌ (ConfigMap만, `configMap.create=false`로 대체 가능) | ❌ | ✅ service-extras ConfigMap | ✅ service-extras ConfigMap | ❌ |
| replicas / PDB / topologySpread / affinity / nodeSelector / tolerations / podAnnotations / resources | ✅ | ✅ | ✅ | ✅ | ✅ |
| Ingress annotation | ✅ | — | — | — | — |

### 앱별 SIGTERM 동작 (upstream v1.6.3 소스)
| 서비스 | 스택 | SIGTERM 시 | 설정 위치 | values/env로 조정 |
|---|---|---|---|---|
| ui | Spring Boot 3.5.16, WebFlux(Reactor Netty) | `server.shutdown: graceful` → 새 요청 거부, 진행 중 요청 마무리(단계당 기본 30초) | `application-prod.yml`, Dockerfile `SPRING_PROFILES_ACTIVE=prod` | 이미 켜짐. 시간은 env `SPRING_LIFECYCLE_TIMEOUT_PER_SHUTDOWN_PHASE`로 가능하나 ui는 차트 ConfigMap이라 넣으려면 ConfigMap을 넘겨받아야 함 |
| carts | Spring Boot 3.5.16, Web(Tomcat) | 같음 | 같음 | service-extras `carts-config`에 env 추가 가능 |
| orders | Spring Boot 3.5.16, Web(Tomcat) | 같음 (+ 종료 시 SQS 클라이언트 정리) | 같음 | service-extras `orders-config`에 env 추가 가능 |
| catalog | Go, gin + `net/http` | `signal.Notify(SIGINT, SIGTERM)` → `srv.Shutdown`(5초 타임아웃, 하드코딩) | `main.go` | ❌ |
| checkout | Node, NestJS 11 | `enableShutdownHooks()` + `tracing.ts`의 SIGTERM 핸들러가 OTel 종료 후 `process.exit(0)` → Nest 종료(진행 중 요청)를 기다리지 않을 수 있음 | `main.ts`, `tracing.ts` | ❌ |

- Java 이미지는 `ENTRYPOINT ["sh","-c","java $JAVA_OPTS -jar ..."]`. AL2023의 `sh`(bash)는 단일 명령이면 exec해서 java가 PID 1이 되므로 SIGTERM이 전달될 것으로 본다 → **C단계에서 `kubectl exec ... -- cat /proc/1/cmdline`으로 확인할 것**.
- 결론: Spring Boot graceful은 이미 켜져 있어서 env 추가는 하지 않았다. grace가 30초로 고정이라 `timeout-per-shutdown-phase`(30초)를 줄이는 효과는 "매달린 요청이 있을 때 SIGKILL 전에 컨텍스트를 닫는다" 정도이고, ui에는 넣을 수 없어서 서비스마다 다르게 두지 않기로 했다. preStop과 함께 fork 차트에서 한 번에 넣는다.

### 정한 시간 값과 근거
| 값 | 지금 | 근거 |
|---|---|---|
| preStop | 없음 (차트 제약) | — |
| terminationGracePeriodSeconds | 30 (기본, 차트 제약) | — |
| ALB deregistration delay | **30초** (기본 300) | 파드는 SIGTERM 후 ≤30초에 죽는다. 그보다 오래 draining해도 받을 곳이 없다. ≥ 진행 중 요청 시간(ms 단위)이어야 하는 조건도 만족 |
| ALB 헬스 체크 | 10초 간격, 타임아웃 5, healthy/unhealthy 2 (LBC 기본 15초) | readiness gate가 ALB Healthy를 기다리므로 drain 속도를 정한다. 약 20초 |
| (fork 후 권장) | preStop sleep 10 → C단계 측정값으로 확정, grace 30, Spring 단계 15초, dereg 30 | 10+15 ≤ 30 ≤ grace. EKS Spot 문서가 grace 30초 이하를 권장 |

### readiness gate를 넣은 방법
- LBC webhook(`mpod.elbv2.k8s.aws`, 차트 3.8.0)의 `namespaceSelector`: `elbv2.k8s.aws/pod-readiness-gate-inject In [enabled]`. Service + TargetGroupBinding + `target-type: ip` 조건은 ui만 만족한다.
- 네임스페이스는 ArgoCD `CreateNamespace=true`가 만들므로 `syncPolicy.managedNamespaceMetadata.labels`로 붙인다 (`CreateNamespace=true`일 때만 동작, ArgoCD 문서).
- ApplicationSet 템플릿은 **문자열 필드만** Go template이 된다 → `templatePatch` 대신 값 자체를 `{{ if eq .svc "ui" }}enabled{{ else }}disabled{{ end }}`로 만들었다. 다른 4개 네임스페이스엔 `disabled`가 붙고 webhook은 무시한다.

## ✅ 검증
| 명령 | 결과 |
|---|---|
| `helm template` 5개 (`common.yaml` + `<svc>.yaml`, 차트 1.6.3) | ui Ingress에 annotation 6개 추가 확인. 5개 모두 replicas 2, PDB `maxUnavailable: 1`. `lifecycle`/`terminationGrace`/`livenessProbe`는 0건(차트 제약 그대로) |
| Go 렌더링 (`text/template` + sprig v3, `missingkey=error`, annotations `map[string]string` — TS-005 교훈) | ui → `enabled`, 나머지 4개 → `disabled`, 에러 없음. 없는 키 참조는 여전히 `map has no entry` 에러 |
| YAML 파싱 | `retail-appset.yaml`(sigs.k8s.io/yaml), `ui.yaml`(helm) 통과 |
| `k6 version` / `k6 inspect` | k6 v2.4.0, 옵션·threshold 5개 정상 |
| `MODE=smoke run.sh` (없는 주소) | 8개 요청 모두 status 0 → `http_conn_errors` 8, 판정 FAIL, 종료 코드 99, results/ 파일 5개 생성 |
| 로컬 `python3 -m http.server` 상대 smoke | POST 4개가 501 → `http_5xx` 4로 집계 (5xx 경로 확인). 결과 파일은 지웠다 |
| `bash -n run.sh mark.sh` | 통과 |

## 📚 배운 것
- **readiness gate와 preStop은 서로 다른 구간을 막는다**: gate = 새 파드가 ALB에서 Healthy가 될 때까지 Ready를 늦춤(시작 쪽, PDB·롤아웃 보호) / preStop = 끝나는 파드의 SIGTERM을 늦춤(종료 쪽, 전파 지연 흡수).
- **deregistration delay는 draining이 "시작된 뒤"의 시간**이다. LBC가 해제 API를 부르기 전 몇 초는 덮지 못한다.
- **EKS 컨트롤 플레인은 이제 7일 안에 한 단계 롤백할 수 있다** (2026 문서). 예전 상식("다운그레이드 불가")을 그대로 쓰지 말고 문서를 확인한다. 조건: 노드가 이전 버전 이하, 애드온 호환, ROLLBACK_READINESS insight.
- **MNG 삭제·desired 축소는 PDB를 지키지 않는다**(15분/5분 뒤 강제 종료). 그래서 Blue/Green에서는 직접 `kubectl drain`으로 비운 뒤 노드 그룹을 지운다.
- **Terraform 함정 2개 (20-eks)**: ① `coalesce(ng.kubernetes_version, var.cluster_version)` → blue를 버전 고정하지 않으면 `cluster_version`만 바꿔도 blue가 제자리 업그레이드된다. ② 모듈 기본 `use_latest_ami_release_version = true` → 새 AMI가 나오면 아무 plan에나 blue `release_version` 변경이 끼어든다. 런북 §4·§5에 plan 확인 항목으로 넣었다.
- **애드온 버전은 `cluster_version`을 따라간다** (`data.aws_eks_addon_version`, `most_recent=false`) → 그냥 apply하면 컨트롤 플레인과 애드온이 한 번에 바뀐다. 측정을 나누려고 런북에서 `-target`으로 컨트롤 플레인만 먼저 올린다.
- k6는 반복마다 쿠키 jar를 비운다 → 매 바퀴 새 세션(새 장바구니). 5xx만 세면 status 0(연결 실패)이 빠지므로 따로 센다.

## 🚨 문제와 해결
- [TS-draft 차트 1.6.3에 preStop·grace 값 없음](../troubleshooting/TS-007-chart-no-prestop.md) — open, C단계 측정 후 결정
- 작업 환경: worktree 격리 검사기가 반복문·`xargs`가 들어간 셸 명령을 거부 → 명령을 풀어서 하나씩 실행했다 (기능 문제 없음)

## ADR 후보 (메인 세션 판단)
- **ADR 후보 1**: Phase 2 무중단 경로를 "values로 가능한 것 + 측정 후 fork 차트" 순서로 진행 (우회 금지)
- **ADR 후보 2**: 노드 그룹 Blue/Green에서 `node_groups`의 모든 키에 `kubernetes_version`을 명시하거나, 20-eks에서 기본값을 `cluster_version`에 묶지 않도록 변경 (infra-core)
- 제안 → **메인이 같은 브랜치에서 반영 (2026-12-29, 사용자 승인)**: 20-eks `use_latest_ami_release_version = false` + `node_groups[*].ami_release_version`(선택), LBC `podDisruptionBudget.maxUnavailable: 1`. 원래 제안: blue/green `use_latest_ami_release_version=false` 또는 AMI 고정, LBC `podDisruptionBudget.maxUnavailable: 1`

## 💰 리소스 상태와 비용
- 클러스터 없음 (A단계). 비용 $0

## 🔎 리뷰 반영 (reviewer, 차단 없음)
| 지적 | 반영 |
|---|---|
| 재구축 직후 ui 파드에 gate가 빠지는 진짜 원인은 라벨이 아니라 **파드 생성 시점에 TGB가 없어서** (ArgoCD가 Deployment·Ingress를 같은 sync로 적용 → ALB/TGB보다 파드가 먼저) | 런북 §1을 "TGB 확인 → `rollout restart` → gate 1/1"의 **항상 하는 단계**로 바꿈. 근본 해결(Ingress를 앞선 sync-wave)은 fork 차트 때 검토 |
| `-target`으로 CP만 올린 뒤 전체 plan에 `module.eks.time_sleep.this[0]` replace가 나옴 (triggers에 `kubernetes_version`) | 런북 §5에 plan 허용 목록(time_sleep replace + 애드온 update만, blue 변경 0, 그 밖의 replace 있으면 중단) |
| 롤백 순서가 모호 | 런북 §11: 노드 1.36 → 애드온을 기록한 이전 버전(특히 kube-proxy) → ROLLBACK_READINESS → update-cluster-version |
| 한 단계 실패가 뒤 단계 오류로 불어남 | `scenario.js`: 실패한 단계에서 바퀴 중단, `step_failures`(step 태그) 추가. smoke에서 요청 8 → 1로 확인 |
| ALB IP 변경 대비 | `options.dns = { ttl: '1m', select: 'roundRobin', policy: 'preferIPv4' }` + README 이유 |
| 참고 | 2-3 `None` 기본 버전이면 중단, 2-5 기준을 "ALLOWED=0 없음"으로, 2-6 `custom-columns`, 애드온 병렬 갱신 문구, §9 AZRebalance·종료 인스턴스 1시간 보존, README 종료 코드 105, `run.sh` VUS>20 가드 |

- 📚 **readiness gate 주입 조건은 "라벨"만이 아니다**: webhook은 파드 생성 순간에 Service ↔ TGB 연결을 본다. GitOps가 리소스를 한 번에 적용하면 컨트롤러가 만드는 리소스(TGB)보다 파드가 먼저 생긴다 → 적용 순서(sync-wave)도 무중단 설정의 일부다.
- 📚 `-target`은 의존 리소스의 "따라 바뀌는 값"을 다음 plan으로 미룬다 → 나눠서 apply할 때는 다음 plan의 허용 목록을 미리 적어 둔다.

## ⏭ 다음 할 일
- [ ] C단계 리허설 (런북 §12): 같은 버전 Blue/Green 교체 + 타깃 해제 지연 측정 + PID 1 확인
- [ ] C단계 결과로 preStop/fork 차트 도입 시점 결정 (메인)
- [ ] D단계 본 업그레이드 (런북 §1~§10) + 결과 리포트
