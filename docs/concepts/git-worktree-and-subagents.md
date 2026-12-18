---
title: "git-worktree-and-subagents"
type: concept
phase: 0
tags:
  - concept
  - git
  - ai-agents
updated: 2026-12-19
---

# git worktree와 서브에이전트 병렬 작업

> 한 줄: **worktree는 한 저장소에서 여러 브랜치를 서로 다른 폴더에 동시에 체크아웃하는 기능이다. 병렬로 일하는 에이전트들이 같은 파일을 덮어쓰지 않게 폴더를 나눠 준다.**
> 관련: [ADR-010](../02-decision-log.md#adr-010) · [05-agent-workflow](../05-agent-workflow.md) · [에이전트 준비 일지](../worklog/2026-12-19-agent-setup.md)

## 왜 필요한가
- Wave 1에서 infra-core, infra-data, platform-gitops가 **동시에** 코드를 쓴다.
- 한 폴더에는 한 번에 한 브랜치만 체크아웃된다. 셋이 한 폴더에서 일하면 변경이 섞이고, 누가 브랜치를 바꾸면 다른 에이전트의 작업 파일이 바뀐다.
- 저장소를 세 번 clone할 수도 있지만 무겁고, 서로의 브랜치를 보려면 원격을 거쳐야 한다.

## 핵심
```bash
git worktree add ../awsproject-infra-core -b wave1/infra-core   # 새 폴더 + 새 브랜치
git worktree list                                               # 체크아웃된 폴더 목록
git worktree remove ../awsproject-infra-core                    # 정리
```
- 모든 worktree가 같은 `.git` 객체 저장소를 공유한다. 한쪽에서 커밋하면 다른 쪽에서 바로 그 브랜치가 보인다.
- **같은 브랜치는 두 worktree에서 동시에 체크아웃할 수 없다** (서로 덮어쓰는 것을 막기 위해).
- 새 브랜치는 기존 커밋을 기준으로 만든다 → 이 프로젝트가 worktree 전에 첫 커밋(`c9ae3c5`)을 먼저 한 이유.

### 서브에이전트
- 메인 세션이 일을 맡기는 별도의 Claude 인스턴스. **대화 맥락 없이** 시작하므로, 읽을 문서와 규칙을 정의 파일(`.claude/agents/*.md`)에 적어 둔다.
- 결과는 메인에게만 돌아온다. 그래서 보고 형식을 정해 두었다 ([05-agent-workflow](../05-agent-workflow.md) §5).
- 병렬이 가능한 조건: 서로 주고받는 값의 이름과 형식이 먼저 정해져 있어야 한다 → [인터페이스 계약](../04-interface-contract.md).

## 이 프로젝트에서 어디에 썼나
| 장치 | 무엇을 막나 |
|---|---|
| 에이전트별 쓰기 경로 | 같은 파일을 두 에이전트가 고치는 충돌 |
| worktree + 자기 브랜치, 병합은 메인 | 작업 중 변경이 섞이는 것 |
| `TS-draft-<agent>-<slug>.md` | 병렬로 `TS-001`을 동시에 만드는 번호 충돌 |
| `.claude/settings.json` deny (apply, destroy, push 등) | 에이전트가 비용이 드는 리소스를 만들거나 원격을 바꾸는 것 |

## 흔한 오해
- **"worktree는 브랜치 복사본이다"** → 폴더만 따로이고 저장소는 하나다. 브랜치를 지우면 모든 worktree에서 사라진다.
- **"병렬이면 무조건 빠르다"** → 계약이 없으면 서로 기다리거나, 다 만든 뒤 맞추느라 더 오래 걸린다. 계약을 바꿔야 하면 멈추고 메인에 보고하는 규칙이 있는 이유.
- **"settings.json으로 막았으니 완벽하다"** → 명령 패턴 기반 차단이다. 예를 들어 다른 형태로 같은 일을 하는 명령까지 다 막는지는 확인 필요. 최종 안전장치는 사람이 직접 apply하는 절차와 Budgets 알림이다.

## 스스로 설명해 보기
- 이미 `main`이 체크아웃된 상태에서 `git worktree add ../x main`을 하면 어떻게 되나? ([퀴즈 실습 3](../study/wave0-quiz.md#실습-3-git-worktree-체험-로컬만))
