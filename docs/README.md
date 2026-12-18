---
title: "docs-index"
type: moc
tags:
  - eks
  - moc
updated: 2026-12-19
---

# 문서 인덱스

> 이 프로젝트는 **배우면서 만드는 포트폴리오**다. 결과물만큼 "무엇을 배웠고, 어떤 문제를 만났고, 어떻게 해결했는지"를 기록하는 것이 중요하다.

## 설계
| 문서 | 내용 |
|---|---|
| [00-roadmap](00-roadmap.md) | 단계별 계획과 완료 기준 |
| [01-phase1-architecture](01-phase1-architecture.md) | Phase 1 상세 설계 |
| [02-decision-log](02-decision-log.md) | ADR (기술 선택과 이유) |
| [03-cost-guardrails](03-cost-guardrails.md) | 비용 규칙과 예상 비용 |
| [04-interface-contract](04-interface-contract.md) | 레이어 사이 값 계약 (outputs, 이름, cluster secret) |
| [05-agent-workflow](05-agent-workflow.md) | 에이전트 역할, 안전 규칙, 기록 규칙 |

## 과정 기록
| 폴더 | 무엇을 | 언제 쓰나 |
|---|---|---|
| [worklog/](worklog/) | 작업 일지: 한 일, 배운 것, 문제, 다음 할 일 | 작업한 날마다 |
| [troubleshooting/](troubleshooting/README.md) | 문제 하나당 문서 하나: 에러 원문 → 가설 → 원인 → 해결 → 재발 방지 | 에러나 예상과 다른 동작을 만났을 때 바로 |
| [concepts/](concepts/) | 작업하며 배운 개념을 내 말로 정리 | 새 개념을 이해했을 때 |
| [retrospective/](retrospective/) | Phase 회고: 결과, 증빙, Top 3 문제, 설계와 달라진 점 | Phase가 끝날 때 |
| [assets/](assets/) | 스크린샷, 그래프, 부하 테스트 결과 | 증빙이 필요할 때 |
| [portfolio/](portfolio/) | 포트폴리오 첫 화면, STAR 사례, 이력서 문장, 증빙 체크리스트 | portfolio-coach가 Wave마다 |
| [study/](study/) | 퀴즈, 실습 과제, 면접 예상 질문 | portfolio-coach가 Wave마다 |

템플릿: [_templates/](_templates/)

## 기록 규칙
1. **에러는 원문 그대로** 붙여 넣는다. 요약하면 나중에 검색할 수 없다.
2. **틀린 가설도 남긴다.** "무엇을 의심했고 어떻게 아니라는 걸 확인했나"가 문제 해결 능력을 보여 준다.
3. 해결하면 **재발 방지**를 코드나 문서에 반영하고 그 위치를 적는다.
4. 설계와 다르게 구현했다면 [02-decision-log](02-decision-log.md)에 ADR을 추가한다.
5. 링크는 표준 마크다운 `[이름](경로.md)`을 쓴다 (GitHub와 Obsidian 모두에서 동작).
6. 볼트 반영: `make sync-vault` (원본은 이 레포의 `docs/`)

## 번호 규칙
- 트러블슈팅: `TS-001-<영문-slug>.md` (순서대로 번호). 에이전트가 쓴 초안은 `TS-draft-<agent>-<slug>.md`이고, 병합할 때 메인이 번호를 붙인다
- 작업 일지: `YYYY-MM-DD-<topic>.md`, 에이전트가 쓰면 `YYYY-MM-DD-<agent>-<topic>.md`
- 회고: `phaseN-retrospective.md`
