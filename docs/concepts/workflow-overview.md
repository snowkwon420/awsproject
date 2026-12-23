---
title: "workflow-overview"
type: concept
tags:
  - concept
  - eks
  - terraform
  - gitops
updated: 2026-12-23
---

# 전체 작업 흐름 한눈에 보기

> bootstrap을 시작하기 전에 정리한 "무엇을, 어떤 도구로, 어떤 순서로 만드는가". 관련: [00-roadmap](../00-roadmap.md) · [01-phase1-architecture](../01-phase1-architecture.md) · [05-agent-workflow](../05-agent-workflow.md)

## 1. 최종 모습

사용자가 ALB 주소로 쇼핑몰에 들어와 주문한다. 그 뒤에서 EKS 클러스터가 서비스 5개를 돌리고, 데이터는 AWS 관리형 DB에 저장된다. 이 상태에서 **클러스터를 업그레이드하거나 새 버전을 배포해도 사용자 요청이 실패하지 않는 것**이 목표다.

```mermaid
flowchart LR
  user((사용자)) --> alb[ALB] --> ui
  subgraph EKS
    ui --> catalog & carts & orders & checkout
  end
  catalog --> mysql[(RDS MySQL)]
  orders --> pg[(RDS PostgreSQL)] & mq[[Amazon MQ]]
  carts --> ddb[(DynamoDB)]
  checkout --> valkey[(ElastiCache)]
```

## 2. 도구마다 맡는 영역 (4개 층)

| 층 | 도구 | 무엇을 관리하나 | 이 프로젝트에서 |
|---|---|---|---|
| ① 누가 들어오나 | Organizations + Identity Center | 계정, 사람, 권한 | ✅ Phase 0-1에서 완료 |
| ② AWS 인프라 | **Terraform** | VPC, EKS, RDS, IAM 등 AWS 리소스 | `terraform/` |
| ③ 클러스터 안 | **ArgoCD (GitOps)** | 컨트롤러, 모니터링, 앱 | `gitops/` |
| ④ 앱 변경 | **GitHub Actions + Argo Rollouts** | 이미지 빌드, 카나리 배포, 자동 롤백 | Phase 3 |

원칙: **각 층은 자기 도구로만 바꾼다.** 콘솔이나 `kubectl`로 손으로 바꾸면 코드와 실제가 어긋난다(drift).

## 3. Terraform의 기본 동작

```text
코드(.tf) ──plan──▶ "무엇이 바뀔지" 미리보기 ──apply──▶ AWS에 실제로 생성/변경
                ▲                                      │
                └────────── state (현재 상태 기록) ◀────┘
```

- **state**: Terraform이 "내가 만든 리소스 목록"을 적어 두는 파일이다. 이게 있어야 다음 apply 때 무엇을 바꿀지 계산한다. 두 사람이 같이 쓰므로 **S3에 두고 잠금(lock)** 을 건다.
- **bootstrap이 먼저인 이유 (닭과 달걀)**: state를 저장할 S3 버킷도 누군가 만들어야 한다. 그래서 bootstrap 레이어만 state를 로컬에 두고 S3 버킷을 만든다. 나머지 레이어는 그 버킷에 state를 저장한다.

### 레이어와 순서
```text
bootstrap (1회, 상시 유지)
   │  S3 state 버킷, ECR, GitHub OIDC
   ▼
10-network ─▶ 20-eks ─▶ 30-data ─▶ 40-platform     (make up: 이 순서로 생성)
   VPC          클러스터     DB/MQ      ArgoCD
◀──────────────────────────────────────────────    (make down: 반대 순서로 삭제)
```
- 레이어를 나누면 **필요한 것만 올리고 내릴 수 있다** (비용 절감).
- 뒤 레이어는 `terraform_remote_state`로 앞 레이어의 출력값(VPC ID 등)을 읽는다. 이름은 [04-interface-contract](../04-interface-contract.md)에 고정했다.

## 4. GitOps: Git이 클러스터의 "정답지"

```text
gitops/ (Git) ◀── ArgoCD가 계속 비교 ──▶ EKS 클러스터
                 다르면 Git 쪽으로 맞춤 (sync)
```
- Terraform은 ArgoCD 설치까지만 하고, 그다음부터 클러스터 안의 것은 ArgoCD가 Git을 보고 만든다 (ADR-004).
- **app-of-apps**: 루트 앱 하나가 나머지 앱 목록을 들고 있다. 루트만 만들면 전부 따라 생긴다.
- **GitOps Bridge**: RDS 주소처럼 Terraform이 만든 값은 ArgoCD cluster secret에 담아 넘긴다 (ADR-011).

## 5. 배포 흐름 (Phase 3)

```text
앱 코드 push ─▶ GitHub Actions: 빌드 → 스캔 → ECR push ─▶ gitops 이미지 태그 PR
                  (OIDC로 AWS 로그인, 장기 키 없음)            │ 병합
                                                              ▼
                     ArgoCD sync ─▶ Argo Rollouts: 10% → 50% → 100%
                                     지표가 나쁘면 자동 롤백
```

## 6. 우리 작업 방식

| 단계 | 누가 | 무엇을 |
|---|---|---|
| 코드 작성 | 에이전트 (infra-core 등) | 각자 worktree에서 작성 → `validate` |
| 리뷰 | reviewer + 메인 + 팀원 | 보안·비용·계약 확인, GitHub PR 리뷰 |
| 적용 | **사람이 직접** | `! make <layer>` (에이전트는 apply 금지) |
| 기록 | 모두 | 작업 일지, 트러블슈팅 → portfolio-coach가 포트폴리오로 정리 |

## 7. 하루 작업 루틴

```bash
aws sso login                 # 1. 로그인 (8시간 유효)
make up                       # 2. 필요한 레이어 올리기 (팀원에게 먼저 알림)
#   ... 작업, 확인, 스크린샷 ...
make down                     # 3. 다 쓰면 내리기 (비용!)
#   4. 작업 일지 작성 → PR
```
bootstrap은 `make down`으로 지우지 않는다. state 버킷이 사라지면 나머지 레이어의 기록도 함께 사라지기 때문이다.
