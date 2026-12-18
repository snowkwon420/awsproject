---
title: "2026-12-19-agent-setup"
type: worklog
phase: 0
tags:
  - worklog
  - eks
  - ai-agents
date: 2026-12-19
---

# 2026-12-19 · Wave 0: 에이전트 분할 준비

## 🎯 목표
- 작업을 서브에이전트로 나눠 병렬로 진행할 수 있는 기반 만들기
- 포트폴리오 기록과 학습을 전담하는 에이전트 추가

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 첫 커밋 (`c9ae3c5`) | ✅ 설계 문서, Terraform 뼈대, 기록 구조. worktree는 커밋이 있어야 만들 수 있어서 먼저 함 |
| 레이어 인터페이스 계약 | ✅ [04-interface-contract](../04-interface-contract.md): outputs, 이름 규칙, cluster secret annotation |
| 협업 규칙 | ✅ [05-agent-workflow](../05-agent-workflow.md): 담당 경로, 안전 규칙, 기록 규칙, 보고 형식 |
| 에이전트 정의 7개 | ✅ `.claude/agents/`: infra-core, infra-data, platform-gitops, reviewer, reliability, cicd, portfolio-coach |
| 안전장치 | ✅ `.claude/settings.json`에서 apply/destroy/import, make up/down, git push, kubectl/helm 변경 명령 차단 |
| ADR 추가 | ✅ ADR-010 (에이전트 분할), ADR-011 (GitOps Bridge) |

## 📚 배운 것
- **서브에이전트**: 메인 세션이 일을 맡기는 별도의 Claude 인스턴스. 대화 맥락 없이 시작하므로 읽을 문서와 규칙을 정의 파일에 명확히 적어야 한다. 결과는 메인에게만 돌아온다.
- **git worktree**: 한 레포에서 여러 브랜치를 서로 다른 폴더에 동시에 체크아웃하는 기능. 에이전트들이 같은 폴더에서 파일을 덮어쓰지 않게 격리한다.
- **인터페이스 계약을 먼저 정하는 이유**: 레이어 사이 값의 이름과 형식이 정해져 있으면, 상대 코드가 아직 없어도 각자 코드를 쓸 수 있다. 팀 개발에서 API 스펙을 먼저 합의하는 것과 같다.
- **GitOps Bridge**: Terraform이 만든 값을 ArgoCD cluster secret의 annotation에 넣고, ApplicationSet이 그 값을 읽어 Helm values로 넘기는 패턴. Git에는 바뀌지 않는 설정만 남는다.

## 🚨 문제와 해결
- **재구축할 때마다 바뀌는 값을 Git에 둘 수 없음** (설계 단계에서 발견)
  - 계약 문서를 쓰다가 확인: 30-data의 엔드포인트를 앱 values에 넣어야 하는데, Amazon MQ 엔드포인트(`b-<uuid>`)와 VPC ID는 다시 만들 때마다 바뀐다. 그대로 두면 `make down && make up`을 할 때마다 values를 고쳐 커밋해야 한다.
  - 검토한 대안: ① Route53 private zone 고정 CNAME → MQ amqps의 TLS 인증서 호스트 이름이 맞지 않음 ② 재구축 후 values를 고치는 스크립트 → 수동 단계와 지저분한 Git 이력
  - 결정: GitOps Bridge (ADR-011). 40-platform이 30-data에도 의존하게 됨
- **병렬 작업 중 트러블슈팅 번호 충돌 가능성**: 여러 worktree에서 동시에 `TS-001`을 만들 수 있다. → 에이전트는 `TS-draft-<agent>-<slug>.md`로 쓰고 병합할 때 번호를 붙이기로 함

## 💰 리소스 상태와 비용
- AWS 리소스 없음 ($0)

## ⏭ 다음 할 일
- [ ] portfolio-coach: 포트폴리오 뼈대 (Wave 0 마무리)
- [ ] 사용자: AWS 자격 증명, kubectl/docker 설치 (Phase 0)
- [ ] Wave 1: infra-core, infra-data, platform-gitops 병렬 실행
