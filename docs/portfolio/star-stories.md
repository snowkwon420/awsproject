---
title: "star-stories"
type: portfolio
status: draft
tags:
  - portfolio
  - star
  - interview
updated: 2026-12-19
---

# STAR 사례

> 면접에서 "어려웠던 문제와 해결"을 물으면 이 사례로 답한다. 기록(작업 일지, 트러블슈팅, ADR)에 있는 사실만 쓴다.
> 지금은 **설계 단계 사례**뿐이다. 설계 사례는 "결과"가 아직 검증 전이므로, 결과 칸에 **검증 계획**을 함께 적고 구축 후 실제 결과로 바꾼다.

## 템플릿

```markdown
## 사례 N. <한 줄 제목: 무엇이 문제였고 무엇으로 풀었나>
- 출처: <작업 일지 / TS 문서 / ADR 링크>
- 키워드: <면접관이 들을 기술 용어 2~3개>

**S (상황)**: 어떤 작업을 하던 중이었나. 환경과 제약(비용, 시간, 재구축 등)
**T (과제)**: 무엇을 지켜야 했나 (완료 기준, 목표 수치)
**A (행동)**: 내가 한 일. 의심한 것 → 확인한 방법 → 검토한 대안과 버린 이유 → 고른 방법
  - 틀린 가설이 있었다면 그대로 쓴다
**R (결과)**: 수치나 확인 가능한 결과. 재발 방지를 어디에 반영했나
**배운 점**: 한두 줄. 다시 한다면?

> 30초 버전: <면접에서 처음 말할 세 문장>
```

---

## 사례 1. 재구축할 때마다 바뀌는 값을 Git에 둘 수 없는 문제
- 출처: [2026-12-19 작업 일지](../worklog/2026-12-19-agent-setup.md) "문제와 해결", [ADR-011](../02-decision-log.md#adr-011), [04-interface-contract](../04-interface-contract.md) §4
- 키워드: GitOps Bridge, ArgoCD ApplicationSet cluster generator, 재현성

**S (상황)**
비용 때문에 인프라를 작업할 때만 띄우고(`make up`) 끝나면 모두 지운다(`make down`). Terraform 레이어 사이에 오가는 값을 정리하는 인터페이스 계약 문서를 쓰고 있었다.

**T (과제)**
Phase 1 완료 기준은 "`make down && make up`으로 처음부터 다시 만들어도 30분 안에 동작"이다. 앱 Helm values에는 30-data가 만든 DB·MQ 엔드포인트가 들어가야 한다.

**A (행동)**
- 계약 표를 채우다가, Amazon MQ 엔드포인트(`b-<uuid>`)와 VPC ID는 **다시 만들 때마다 값이 바뀐다**는 것을 확인했다. values 파일(`gitops/apps/values/*.yaml`)에 직접 적으면 재구축할 때마다 Git을 고쳐 커밋해야 한다.
- 대안 두 가지를 검토하고 버렸다.
  1. Route53 private hosted zone에 고정 CNAME → MQ는 amqps(TLS)라서 인증서의 호스트 이름과 CNAME이 맞지 않아 연결이 실패할 수 있다
  2. 재구축 후 values를 고치는 스크립트 → 수동 단계가 생기고 Git 이력이 의미 없는 커밋으로 지저분해진다
- **GitOps Bridge** 패턴을 골랐다. 40-platform(Terraform)이 다른 레이어의 outputs를 읽어 ArgoCD cluster secret의 annotation에 넣고, ApplicationSet이 cluster generator로 그 값을 읽어 Helm values에 주입한다. Git에는 바뀌지 않는 설정만 남는다.
- annotation 키 9개를 계약 문서에 먼저 고정해, Terraform을 쓰는 에이전트와 gitops를 쓰는 에이전트가 서로 기다리지 않고 동시에 작업할 수 있게 했다.

**R (결과)**
- 설계에 반영: ADR-011, 계약 §4. 대가로 40-platform이 30-data에도 의존하게 되었다(apply 순서는 원래와 같아 영향 없음).
- 검증 예정: Phase 1 완료 기준 8번(재구축). 재구축 전·후로 values 변경 커밋이 없는지 확인한다 → `<구축 후 기입>`

**배운 점**
"재구축해도 똑같이 동작한다"는 목표는 코드뿐 아니라 **값이 어디에 사는지**까지 설계해야 지켜진다. 바뀌는 값은 그 값을 만든 쪽(Terraform)이 런타임에 넘기고, Git에는 바뀌지 않는 것만 둔다.

> 30초 버전: 인프라를 매번 지웠다 다시 만드는 환경이었는데, MQ 엔드포인트처럼 재생성 때마다 바뀌는 값을 Git의 Helm values에 넣으면 매번 커밋해야 하는 문제가 있었습니다. DNS 별칭은 TLS 호스트 이름 문제로, 수정 스크립트는 수동 단계 때문에 버렸고, Terraform이 ArgoCD cluster secret annotation에 값을 넣고 ApplicationSet이 읽어 가는 GitOps Bridge 패턴으로 설계했습니다. 재구축 검증은 `<구축 후 기입>`.

---

## 사례 2. 샘플 앱 기본값이 무중단이 아니라는 것을 설계 전에 발견
- 출처: [2026-12-18 작업 일지](../worklog/2026-12-18-design.md) "샘플 앱 분석", [01-phase1-architecture](../01-phase1-architecture.md) §3, §6
- 키워드: PodDisruptionBudget, replicas, upstream 코드 리딩

**S (상황)**
retail-store-sample-app의 서비스별 Helm 차트를 그대로 쓰고 values만 이 레포에서 관리하기로 했다. Phase 2 목표는 EKS 업그레이드 중 5xx 0건이다.

**T (과제)**
설계 문서를 쓰기 전에, 차트를 그대로 띄웠을 때 노드 교체를 견딜 수 있는지 알아야 했다.

**A (행동)**
- 설계 전에 upstream 레포를 clone해서 차트의 `values.yaml`과 빌드 설정을 직접 읽었다.
- 확인한 것: `replicaCount: 1`, `podDisruptionBudget.enabled: false`가 기본. 이미지는 amd64/arm64 multi-arch(`nx.json`). `secret.create` 옵션 존재. `recommendations` 서비스는 문서만 있고 구현이 없음. upstream Terraform 기본 사양은 Aurora `db.t3.medium`, `mq.m5.large`, OpenSearch.
- 설계에 반영했다.
  - 모든 서비스에 replicas 2, PDB `maxUnavailable: 1`, zone topologySpread를 **Phase 1부터** 공통 기준으로 둔다 (`minAvailable: 2`와 replicas 2를 함께 쓰면 drain이 멈추므로 `maxUnavailable`만 사용)
  - multi-arch 확인 → Graviton(arm64) 노드 선택 근거가 됨 (ADR-005)
  - `secret.create=false` + ESO (ADR-007)
  - 백엔드는 최소 사양으로 낮춤 (ADR-002), recommendations는 제외

**R (결과)**
- 설계 문서 §3, §6과 `gitops/README.md` 공통 values 기준에 반영.
- 검증 예정: Phase 1에서 `kubectl get pdb -A`, 파드 분산 확인. Phase 2에서 업그레이드 중 k6 5xx → `<측정 후 기입>`

**배운 점**
작업 일지 원문: "차트의 `values.yaml`을 보고 나서야 'replicas 1, PDB 꺼짐'이 기본이라는 걸 알았다. 그대로 띄웠으면 Phase 2에서 무중단이 깨졌을 것이다." → 남의 차트를 쓸 때는 기본값을 믿지 말고 먼저 읽는다.

> 30초 버전: 샘플 앱 차트를 쓰기 전에 upstream 코드를 읽어 보니 replicas 1, PDB 꺼짐이 기본이라 노드를 하나만 교체해도 서비스가 끊기는 구성이었습니다. 그래서 replicas 2, PDB maxUnavailable 1, AZ 분산을 Phase 1부터 공통 기준으로 넣었고, 같은 분석에서 multi-arch 이미지를 확인해 Graviton 노드를 고르는 근거로 썼습니다.

---

## 작은 사례 (면접 보조 소재)

설계 단계에서 있었던 작은 결정들이다. 단독 STAR로는 약하지만 "어떻게 일하나"를 보여 줄 때 쓴다.

| 상황 | 행동 | 결과 | 출처 |
|---|---|---|---|
| EKS 버전이 표준 지원을 벗어나면 컨트롤 플레인 요금이 6배($0.10 → $0.60/h)가 된다는 것을 알게 됨 | 표준 지원 중 N-1 버전으로 시작하고, 연장 지원 버전은 금지 | Phase 2 업그레이드 연습 대상이 자연스럽게 생김. 비용 규칙에 반영 | [설계 일지](../worklog/2026-12-18-design.md), [03-cost-guardrails](../03-cost-guardrails.md) |
| 여러 에이전트가 worktree에서 동시에 트러블슈팅 문서를 쓰면 `TS-001` 번호가 충돌할 수 있음 | 에이전트는 `TS-draft-<agent>-<slug>.md`로 쓰고 병합할 때 메인이 번호를 붙이기로 함 | 기록 규칙에 반영 | [에이전트 준비 일지](../worklog/2026-12-19-agent-setup.md), [05-agent-workflow](../05-agent-workflow.md) |
| Obsidian `[[위키링크]]`가 GitHub에서 깨지고, 볼트에 같은 이름의 노트(`00-roadmap`)가 있어 링크가 모호함 | 레포 원본은 표준 마크다운 링크, 볼트로 동기화할 때 `EKS-` 접두사로 이름 변경 | `make sync-vault`, 기록 규칙 5번 | [설계 일지](../worklog/2026-12-18-design.md) |
| worktree는 커밋이 하나도 없는 레포에서는 만들 수 없음 | 병렬 작업 전에 첫 커밋(`c9ae3c5`)을 먼저 함 | Wave 1 준비 완료 | [에이전트 준비 일지](../worklog/2026-12-19-agent-setup.md) |

## 구축 후 채울 자리
- 사례 3 (Phase 1): `<트러블슈팅 문서가 생기면 STAR로 옮긴다>`
- 사례 4 (Phase 2): `<업그레이드 중 문제>`
- 사례 5 (Phase 3): `<배포 파이프라인 문제>`
