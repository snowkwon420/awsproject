---
title: "00-roadmap"
type: project
status: active
tags:
  - personal-project
  - eks
updated: 2026-12-23
---

# EKS Retail Store 프로젝트 로드맵

> 목적: EKS 기반 AWS 인프라 구축과 운영
> 샘플 앱: [aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app)
> 스택: Terraform · EKS · AWS 관리형 백엔드 · GitHub Actions + ArgoCD + Argo Rollouts · ap-northeast-2
> 문서: [01-phase1-architecture](01-phase1-architecture.md) · [02-decision-log](02-decision-log.md) · [03-cost-guardrails](03-cost-guardrails.md)

## 진행 원칙
- 단계마다 **문서 → 코드 → 검증** 순서로 진행한다. 완료 기준을 통과해야 다음 단계로 넘어간다
- Terraform 레이어를 나눠서 필요할 때만 띄운다
- EKS는 표준 지원 버전 중 N-1로 시작한다 (Phase 2 업그레이드 연습용)

## 작업 방식
- 역할별 서브에이전트로 나눠서 진행한다 → [05-agent-workflow](05-agent-workflow.md), ADR-010
- Wave 0 (계약·에이전트 정의) ✅ → Wave 1 (코드 병렬 작성) ✅ PR #1~#3 → Wave 2 (사용자가 직접 apply) → Wave 3 (Phase 2·3 병렬)

## Phase 0. 준비
- [x] AWS 계정 구조: Organizations(관리 계정 snowkwon + 멤버 계정 `awsproject-dev`), IAM Identity Center, 2인 사용자 → ADR-012, [TS-001](troubleshooting/TS-001-free-plan-blocks-identity-center.md)
- [x] AWS 자격 증명 설정 (`aws configure sso`, 프로필 `awsproject`) — 나 ✅ / 팀원 ⬜
- [x] `kubectl` 1.38, `tflint` 0.66 설치 / [ ] `docker` (Phase 3 전까지)
- [x] AWS Budgets 알림 (관리 계정 콘솔: zero-spend, 월 $50) → ADR-012
- [x] GitHub 레포 생성 (public [snowkwon420/awsproject](https://github.com/snowkwon420/awsproject), `main` 보호: PR + 리뷰 1명), retail-store-sample-app fork
- [ ] 팀원: GitHub collaborator 초대, Identity Center 로그인, 도구 설치 (Windows는 WSL2)
- [x] `terraform/bootstrap` apply (S3 state, ECR 5개, GitHub OIDC 역할) → bootstrap state도 S3로 이전 (ADR-013)

## Phase 1. 구축해서 띄우기 → [01-phase1-architecture](01-phase1-architecture.md)
- [x] 10-network / 20-eks / 30-data / 40-platform
- [x] ArgoCD로 플랫폼 컴포넌트와 앱 배포
- [x] **완료 기준**: ALB 주소로 접속해 주문 완료 ✅ (2026-12-24). `make down && make up`으로 다시 만들어도 30분 안에 동작 ✅ **28분 23초** (`make up-timed`, SQS 전환 후) ([작업 일지](worklog/2026-12-24-phase1-rebuild.md))

## Phase 2. 무중단 클러스터 패치
- 진행 (2026-12-29): A단계 준비(PR #6) ✅ → C단계 리허설 **FAIL**(5xx 29 + 타임아웃 12, 모두 파드 종료 순간) → 차트 fork(preStop, maxUnavailable 0) 후 재측정 → D단계 ([리허설 일지](worklog/2026-12-29-phase2-rehearsal.md))
- [ ] 앱 준비: replicas 2 이상, PDB, probe, preStop, topologySpread, ALB deregistration delay
- [ ] k6 부하 스크립트와 측정 대시보드
- [ ] 런북: 사전 점검(Upgrade Insights, 사용 중단 API) → 컨트롤 플레인 → 애드온 → 노드 그룹 Blue/Green 교체
- [ ] **완료 기준**: 업그레이드하는 동안 k6 5xx 0건, 결과 리포트 작성

## Phase 3. 무중단 배포 파이프라인
- [ ] CI: GHA → OIDC → 빌드, 스캔 → ECR → gitops 이미지 태그 PR
- [ ] CD: ArgoCD app-of-apps, Argo Rollouts (ui는 ALB 카나리, 백엔드는 카나리 또는 Blue-Green)
- [ ] AnalysisTemplate (Prometheus 에러율, p95)
- [ ] **완료 기준**: 정상 버전은 자동 승격, 버그 버전은 자동 롤백. 두 경우 모두 k6 5xx 0건
