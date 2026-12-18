---
title: "2026-12-19-portfolio-coach-wave0"
type: worklog
phase: 0
tags:
  - worklog
  - eks
  - portfolio
date: 2026-12-19
---

# 2026-12-19 · portfolio-coach: Wave 0 포트폴리오·학습 뼈대

## 🎯 목표
- Wave 0 마무리: 포트폴리오 첫 화면, 증빙 체크리스트, 이력서 문장, STAR 사례, 퀴즈, 면접 질문, 빠진 개념 노트

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 포트폴리오 첫 화면 [portfolio/README](../portfolio/README.md) | ✅ 문제의식, mermaid 2개(설계 기준), ADR 링크 스택 표, 성과 표(전부 `<측정 후 기입>`), 진행 현황 |
| [evidence-checklist](../portfolio/evidence-checklist.md) | ✅ Wave 0 ~ Phase 3, ⚠(내리기 전) / 📝(언제든) 구분, `docs/assets/phaseN/` 경로 |
| [resume-bullets](../portfolio/resume-bullets.md) | ✅ 10개 초안, 문장마다 채울 증빙 |
| [star-stories](../portfolio/star-stories.md) | ✅ 템플릿 + 설계 단계 사례 2개(GitOps Bridge, upstream 기본값) + 작은 사례 4개. 결과는 검증 예정으로 표시 |
| [wave0-quiz](../study/wave0-quiz.md) | ✅ 12문항 + 실습 3개(validate, describe-cluster-versions, worktree) |
| [interview](../study/interview.md) | ✅ 17문항, 설계 의도 기준 |
| 개념 노트 5개 | ✅ [gitops-bridge](../concepts/gitops-bridge.md), [terraform-layers-and-backend](../concepts/terraform-layers-and-backend.md), [pod-identity-vs-irsa](../concepts/pod-identity-vs-irsa.md), [eks-version-lifecycle](../concepts/eks-version-lifecycle.md), [git-worktree-and-subagents](../concepts/git-worktree-and-subagents.md). 기존 phase1-concepts는 수정 안 함 |

검증: 새 문서의 상대 링크 전부 존재 확인 (깨진 링크 0).

## 📚 배운 것
- **설계 단계 STAR는 결과가 비어 있다**: 결과 칸을 지어내지 않고 "검증 계획 + `<구축 후 기입>`"으로 두면, 면접에서 "아직 검증 전"이라고 정직하게 말할 수 있다.
- **증빙은 내리기 전에**: 이 프로젝트는 매번 `make down`을 하므로 클러스터 안의 화면·그래프(Prometheus 보존 3일, PV 삭제)는 다시 찍을 수 없다.

## 🚨 문제와 해결 / 확인 필요 (다른 문서, 메인에 보고)
- ApplicationSet 템플릿 문법: 계약 §4는 `{{metadata.annotations.<key>}}`(fasttemplate). `goTemplate: true`를 쓰면 `{{ .metadata.annotations.<key> }}` → platform-gitops 구현 때 맞춰야 함
- `make down`의 `kubectl delete applications --all`: ApplicationSet이 남아 있으면 Application을 다시 만들 수 있음 → ApplicationSet·루트 앱 삭제 순서 확인 필요
- Gateway 엔드포인트의 NAT 비용 절감은 private ECR 기준. Phase 1의 upstream public ECR 이미지에는 해당하지 않을 수 있음 → 구축 후 NAT 처리량으로 확인
- `terraform/40-platform/main.tf` TODO와 루트 `README.md`에 cluster secret(GitOps Bridge) 항목이 없음 (설계 §12와 계약에는 있음)
- 설계 §8의 역할·SG 이름(`lbc`, `rds-mysql`)이 계약 §3(`retail-lbc`, `retail-mysql`)과 표기가 다름 → 계약이 기준
- ECR 이름은 `retail-store-sample-cart`(단수), 서비스·네임스페이스는 `carts` → upstream 이미지 이름을 따른 것인지 확인 필요

## 💰 리소스 상태와 비용
- AWS 리소스 없음 ($0)

## ⏭ 다음 할 일
- [ ] 사용자: 퀴즈 풀기, 실습 1·3 (자격 증명 없이 가능)
- [ ] Phase 0 후: 실습 2, `phase0/` 증빙 저장
- [ ] Wave 1 끝: 에이전트 작업 일지에서 개념 후보·버전 선택 이유를 모아 wave1-quiz, 개념 노트 추가
