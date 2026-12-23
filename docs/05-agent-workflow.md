---
title: "05-agent-workflow"
type: project
status: active
tags:
  - personal-project
  - eks
  - ai-agents
updated: 2026-12-19
---

# 에이전트 협업 규칙

> 이 프로젝트는 Claude Code 서브에이전트에게 작업을 나눠 맡긴다. 이 문서는 누가 무엇을 맡고, 어떤 규칙으로 협업하는지 정한다.
> 에이전트 정의: `.claude/agents/*.md` · 값 계약: [04-interface-contract](04-interface-contract.md) · 결정 배경: ADR-010

## 1. 구성

| 에이전트 | 맡는 일 | 쓰기 가능한 경로 | 투입 |
|---|---|---|---|
| **메인 세션** | 조율, 계약 관리, 병합, ADR, 로드맵 | `docs/0*.md`, `README.md`, `Makefile`, `.claude/` | 항상 |
| `infra-core` | bootstrap, VPC, EKS | `terraform/bootstrap/`, `terraform/10-network/`, `terraform/20-eks/` | Wave 1 |
| `infra-data` | RDS, DynamoDB, ElastiCache, MQ, Secrets | `terraform/30-data/` | Wave 1 |
| `platform-gitops` | ArgoCD 설치, 플랫폼 컴포넌트, 앱 values | `terraform/40-platform/`, `gitops/` | Wave 1 |
| `reviewer` | 보안·비용·정확성 리뷰 (읽기 전용) | 없음 (리포트만 반환) | 각 Wave 끝 |
| `reliability` | 무중단 패치 준비, k6, 런북 | `loadtest/`, `docs/runbooks/`, `gitops/apps/values/` (Phase 2 항목만) | Wave 3 |
| `cicd` | GHA 파이프라인, Rollouts 전략 | `.github/workflows/`, `gitops/apps/rollouts/` | Wave 3 |
| `portfolio-coach` | 포트폴리오 자료 정리, 학습 지원 | `docs/portfolio/`, `docs/study/`, `docs/concepts/`, `docs/retrospective/`, `docs/assets/` | 각 Wave 끝 |

공통 쓰기 경로: 모든 에이전트는 `docs/worklog/`와 `docs/troubleshooting/`에 **자기 이름이 들어간 파일만** 새로 만들 수 있다.

## 2. 진행 순서

| Wave | 내용 | 병렬 |
|---|---|---|
| 0 | 첫 커밋, 계약, 에이전트 정의, 포트폴리오 뼈대 | 메인 + coach |
| 1 | Terraform/GitOps 코드 작성 → `validate` → reviewer 리뷰 → 수정 | infra-core, infra-data, platform-gitops |
| 2 | 사용자가 직접 apply (bootstrap → 10 → 20 → 30 → 40), Phase 1 완료 기준 확인 | 순차 |
| 3 | Phase 2 무중단 패치, Phase 3 무중단 배포 | reliability, cicd |

## 3. 안전 규칙

1. **에이전트는 AWS 리소스를 만들거나 지우지 않는다.** `terraform apply/destroy/import`, `make up/down/bootstrap/<layer>`, `git push`는 프로젝트 설정(`.claude/settings.json`)에서 막혀 있다. apply는 사용자가 `! make <layer>`로 직접 실행한다 (학습 목적 + 비용 통제).
2. 허용: `terraform fmt`, `terraform init -backend=false`, `terraform validate`, `helm template`, `kubectl kustomize`, 읽기 전용 `aws` 조회. `terraform plan`은 bootstrap apply 이후에만 가능하다.
3. **Wave 1 에이전트는 각자 git worktree에서 작업한다.** 자기 브랜치에 커밋까지만 하고, 병합은 메인이 한다.
4. 계약([04-interface-contract](04-interface-contract.md))과 다르게 만들어야 하면 멈추고 메인에 보고한다. 임의로 바꾸지 않는다.
5. 비밀값(비밀번호, 키, 실제 계정 ID, 내 IP)은 Git에 넣지 않는다. `*.tfvars`는 gitignore 대상이다.
6. **레포는 public**이다 ([snowkwon420/awsproject](https://github.com/snowkwon420/awsproject)). 문서와 스크린샷의 계정 ID, 이메일, 포털 URL은 가린다. `main`은 보호되어 있어서 PR과 리뷰 1명을 거쳐 병합한다 (2인 협업).
7. AWS 관련 사실은 **설치된 AWS 스킬(`aws-iam`, `aws-containers`, `aws-database` 등)과 aws-mcp**로 먼저 확인한다. aws-mcp는 읽기 전용으로만 쓴다.

## 4. 기록 규칙 (포트폴리오)

이 프로젝트의 핵심 결과물은 **과정 기록**이다. 모든 에이전트는 작업을 마치기 전에 아래를 남긴다.

| 무엇을 | 파일 | 비고 |
|---|---|---|
| 작업 일지 | `docs/worklog/YYYY-MM-DD-<agent>-<topic>.md` | 템플릿 `docs/_templates/worklog.md`. 고른 모듈/차트 버전과 이유 포함 |
| 트러블슈팅 | `docs/troubleshooting/TS-draft-<agent>-<slug>.md` | 에러 원문, 틀린 가설까지. **번호는 메인이 병합할 때 붙인다** (병렬 작업 중 번호 충돌 방지) |
| 개념 후보 | 작업 일지의 `📚 배운 것` 섹션 | 개념 노트 작성은 portfolio-coach가 한다 |
| 설계 변경 | 작업 일지에 "ADR 후보"로 표시 | ADR 작성은 메인이 한다 |

## 5. 보고 형식

에이전트는 끝나면 메인에게 아래 형식으로 돌려준다.

```text
## 결과
- 한 일 / 만든 파일
- 검증: 실행한 명령과 결과 (fmt, validate 등)
## 계약 관련
- 지킨 것 / 바꿔야 할 것 (있으면)
## 남은 문제
- 미해결, 사용자 결정이 필요한 것
## 기록
- 작업 일지, 트러블슈팅 draft 경로
```
