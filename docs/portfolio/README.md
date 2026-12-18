---
title: "portfolio"
type: portfolio
status: draft
tags:
  - portfolio
  - eks
  - terraform
  - gitops
updated: 2026-12-19
---

# EKS Retail Store — 무중단 패치와 무중단 배포를 검증하는 AWS 인프라

> **한 줄 소개**: Terraform으로 서울 리전에 EKS와 AWS 관리형 백엔드를 만들고, 클러스터 업그레이드와 앱 배포를 하는 동안 **사용자 요청이 한 건도 실패하지 않는지(5xx 0건)** 부하 테스트로 측정하는 프로젝트.

> ⚠ **현재 상태: Wave 0 (설계 완료, 구현 전)**. 아래 성과 수치는 모두 측정 전이다. 측정한 값만 채운다.

## 1. 왜 이 프로젝트인가 (문제의식)

쿠버네티스 클러스터는 "띄우는 것"보다 **"운영하면서 바꾸는 것"** 이 더 어렵다.

- **EKS 버전은 계속 올려야 한다.** 표준 지원이 끝나면 연장 지원으로 넘어가고 컨트롤 플레인 요금이 시간당 $0.10에서 $0.60으로 오른다([03-cost-guardrails](../03-cost-guardrails.md)). 그런데 업그레이드는 노드를 교체하는 일이라서, 준비 없이 하면 서비스가 끊긴다.
- **배포할 때마다 장애 위험이 있다.** 새 버전에 버그가 있으면 사용자가 바로 에러를 본다. 일부 트래픽에만 먼저 내보내고, 지표가 나쁘면 자동으로 되돌리는 장치가 필요하다.
- **샘플 앱 기본값은 무중단이 아니다.** upstream Helm 차트를 읽어 보니 `replicaCount: 1`, `podDisruptionBudget.enabled: false`가 기본이었다. 그대로 띄우면 노드 하나만 교체해도 서비스가 끊긴다 → [STAR 사례 2](star-stories.md#사례-2-샘플-앱-기본값이-무중단이-아니라는-것을-설계-전에-발견)

그래서 목표를 세 단계로 잡았다.

| Phase | 목표 | 완료 기준 |
|---|---|---|
| 1 | 구축해서 띄우기 | ALB 주소로 주문 완료. `make down && make up` 후 30분 안에 다시 동작 |
| 2 | 무중단 클러스터 패치 | EKS 업그레이드 중 k6 5xx 0건 |
| 3 | 무중단 배포 파이프라인 | 정상 버전 자동 승격, 버그 버전 자동 롤백. 두 경우 모두 k6 5xx 0건 |

출처: [00-roadmap](../00-roadmap.md)

## 2. 아키텍처

설계 기준: [01-phase1-architecture](../01-phase1-architecture.md) (구현 후 실제 구성과 다르면 이 그림을 고친다)

```mermaid
flowchart LR
  user((사용자)) --> alb[ALB 1개 공유<br/>public subnet]
  subgraph VPC["VPC 10.0.0.0/16 · ap-northeast-2 · 3 AZ"]
    alb --> ui
    subgraph EKS["EKS · private subnet · Graviton Spot 노드 3대"]
      ui[ui] --> catalog & carts & orders & checkout
      checkout --> orders
      argocd[ArgoCD] -.sync.-> ui
      eso[External Secrets]
      prom[Prometheus/Grafana]
    end
    subgraph DATA["database subnet · Single-AZ"]
      mysql[(RDS MySQL<br/>catalog)]
      pg[(RDS PostgreSQL<br/>orders)]
      valkey[(ElastiCache Valkey<br/>checkout)]
      mq[[Amazon MQ RabbitMQ<br/>orders]]
    end
    catalog --> mysql
    orders --> pg & mq
    checkout --> valkey
    nat[NAT GW x1]
  end
  carts -->|Gateway Endpoint| ddb[(DynamoDB<br/>carts)]
  eso --> sm[Secrets Manager]
  EKS --> nat --> ecr[ECR / 인터넷]
  gh[GitHub] -.-> argocd
```

### 누가 무엇을 관리하나

```mermaid
flowchart LR
  subgraph TF["Terraform (레이어별 state, S3)"]
    b[bootstrap<br/>상시 유지] --> n[10-network] --> e[20-eks] --> d[30-data] --> p[40-platform<br/>ArgoCD 설치]
  end
  p -->|cluster secret annotation<br/>GitOps Bridge| as[ApplicationSet]
  subgraph GIT["Git (gitops/) → ArgoCD"]
    as --> apps[앱 5개 Helm values]
    pl[LBC · ESO · Rollouts · 모니터링]
  end
```

- Terraform은 AWS 리소스와 ArgoCD 설치까지, 클러스터 안의 나머지는 ArgoCD가 Git을 보고 맞춘다 ([ADR-004](../02-decision-log.md#adr-004))
- 재구축할 때마다 바뀌는 값(MQ 엔드포인트, VPC ID)은 Git에 적지 않고 cluster secret annotation으로 넘긴다 ([ADR-011](../02-decision-log.md#adr-011), [개념 노트](../concepts/gitops-bridge.md))

## 3. 기술 스택과 선택 이유

| 영역 | 선택 | 왜 (한 줄) | 근거 |
|---|---|---|---|
| IaC | Terraform, 레이어 5개로 state 분리 | 필요한 레이어만 올리고 내려 비용을 아끼고, 실수의 영향 범위를 줄인다 | [ADR-001](../02-decision-log.md#adr-001) |
| 백엔드 | RDS ×2, DynamoDB, ElastiCache Valkey, Amazon MQ (Single-AZ 최소 사양) | 실무에 가까운 관리형 구성. 검증 대상은 DB 장애 조치가 아니라 클러스터·배포 무중단 | [ADR-002](../02-decision-log.md#adr-002) |
| 네트워크 | NAT 1개 + S3/DynamoDB Gateway 엔드포인트 | NAT는 개당 월 약 $45. AZ a 장애 위험은 실습 환경이라 감수 | [ADR-003](../02-decision-log.md#adr-003) |
| 경계 | Terraform = AWS + ArgoCD 설치, ArgoCD = 클러스터 안 전부 | 같은 대상을 두 도구가 관리하면 서로 덮어쓴다 | [ADR-004](../02-decision-log.md#adr-004) |
| 노드 | Graviton(arm64) Spot Managed Node Group, Blue/Green 구조 | 가장 큰 가변 비용을 줄이고, 업그레이드 때 노드 그룹 통째 교체를 연습 | [ADR-005](../02-decision-log.md#adr-005) |
| 파드 IAM | EKS Pod Identity | 클러스터마다 OIDC 공급자·신뢰 정책을 다시 만들 필요가 없어 재구축이 쉽다 | [ADR-006](../02-decision-log.md#adr-006) |
| 시크릿 | Secrets Manager + External Secrets Operator | Git에 비밀번호가 들어가지 않는다 | [ADR-007](../02-decision-log.md#adr-007) |
| 인입 | AWS LBC + ALB 1개(IngressGroup) | Argo Rollouts의 ALB 가중치 카나리를 쓰기 위해 | [ADR-008](../02-decision-log.md#adr-008) |
| CD | GitHub Actions(OIDC) + ArgoCD + Argo Rollouts | 장기 키 없이 빌드, Git이 배포의 기준, 지표로 자동 승격·롤백 | [ADR-009](../02-decision-log.md#adr-009) |
| 작업 방식 | 역할별 AI 서브에이전트 + 인터페이스 계약, apply는 사람이 | 병렬로 코드를 쓰되 비용이 드는 실행은 직접 통제 | [ADR-010](../02-decision-log.md#adr-010) |
| 값 전달 | GitOps Bridge (cluster secret annotation) | 재구축해도 Git을 고치지 않는다 | [ADR-011](../02-decision-log.md#adr-011) |

## 4. 핵심 성과 (측정 후 기입)

> 측정하지 않은 값은 쓰지 않는다. 각 값의 증빙 위치는 [evidence-checklist](evidence-checklist.md)에 있다.

| 지표 | 값 | 측정 방법 | 증빙 |
|---|---|---|---|
| 전체 재구축 시간 (`make down && make up` → E2E 주문 성공) | `<측정 후 기입>` 분 (목표 30분 이내) | 시작·끝 시각 기록 | `docs/assets/phase1/` |
| EKS 업그레이드 중 5xx 건수 | `<측정 후 기입>` 건 (목표 0) | k6 리포트 | `docs/assets/phase2/` |
| 업그레이드 중 p95 지연 시간 | `<측정 후 기입>` ms | k6 리포트 | `docs/assets/phase2/` |
| 업그레이드 전체 소요 시간 (컨트롤 플레인 + 애드온 + 노드) | `<측정 후 기입>` 분 | 런북 단계별 시각 | `docs/assets/phase2/` |
| 카나리 배포 중 5xx 건수 (정상 / 버그 버전) | `<측정 후 기입>` / `<측정 후 기입>` 건 | k6 리포트 | `docs/assets/phase3/` |
| 버그 버전 자동 롤백까지 걸린 시간 | `<측정 후 기입>` 분 | Rollouts 이벤트 시각 | `docs/assets/phase3/` |
| 실제 월 비용 (작업한 시간 기준) | `<측정 후 기입>` USD (예상 80시간 ≈ $30) | Cost Explorer | `docs/assets/phase1/` |
| 시간당 비용 (모두 띄운 상태) | `<측정 후 기입>` USD (예상 ≈ $0.35) | Cost Explorer | `docs/assets/phase1/` |

## 5. 대표 문제 해결 사례

| # | 사례 | 단계 | 문서 |
|---|---|---|---|
| 1 | 재구축할 때마다 바뀌는 값을 Git에 둘 수 없음 → GitOps Bridge | 설계 (Wave 0) | [STAR 사례 1](star-stories.md#사례-1-재구축할-때마다-바뀌는-값을-git에-둘-수-없는-문제) |
| 2 | upstream 차트 기본값(replicas 1, PDB 꺼짐) 발견 → 설계에 반영 | 설계 | [STAR 사례 2](star-stories.md#사례-2-샘플-앱-기본값이-무중단이-아니라는-것을-설계-전에-발견) |
| 3 | `<구축 중 트러블슈팅으로 채움>` | Phase 1 | `docs/troubleshooting/TS-xxx` |
| 4 | `<업그레이드 중 트러블슈팅으로 채움>` | Phase 2 | `docs/troubleshooting/TS-xxx` |
| 5 | `<배포 파이프라인 트러블슈팅으로 채움>` | Phase 3 | `docs/troubleshooting/TS-xxx` |

전체 목록: [troubleshooting 인덱스](../troubleshooting/README.md)

## 6. 진행 현황

| 단계 | 상태 | 비고 |
|---|---|---|
| Wave 0: 설계, 인터페이스 계약, 에이전트 정의, 포트폴리오 뼈대 | ✅ 완료 (2026-12-19) | [설계 일지](../worklog/2026-12-18-design.md), [에이전트 준비 일지](../worklog/2026-12-19-agent-setup.md) |
| Phase 0: 자격 증명, 도구, Budgets, bootstrap | ⏳ 시작 전 | kubectl, docker, AWS 자격 증명 아직 없음 |
| Wave 1: Terraform/GitOps 코드 작성 → validate → 리뷰 | ⏳ 시작 전 | |
| Wave 2 / Phase 1: 사용자가 직접 apply, E2E | ⏳ 시작 전 | |
| Wave 3 / Phase 2: 무중단 클러스터 패치 | ⏳ 시작 전 | |
| Wave 3 / Phase 3: 무중단 배포 파이프라인 | ⏳ 시작 전 | |

## 7. 더 보기
- 설계: [로드맵](../00-roadmap.md) · [아키텍처](../01-phase1-architecture.md) · [ADR](../02-decision-log.md) · [비용](../03-cost-guardrails.md) · [계약](../04-interface-contract.md)
- 이력서 문장 초안: [resume-bullets](resume-bullets.md) · STAR 사례: [star-stories](star-stories.md) · 증빙: [evidence-checklist](evidence-checklist.md)
- 학습: [Wave 0 퀴즈](../study/wave0-quiz.md) · [면접 예상 질문](../study/interview.md)
