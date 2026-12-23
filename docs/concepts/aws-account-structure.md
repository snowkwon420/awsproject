---
title: "aws-account-structure"
type: concept
phase: 0
tags:
  - concept
  - aws-account
  - iam
updated: 2026-12-23
---

# AWS 계정 구조: Organizations와 IAM Identity Center

> 한 줄: **AWS 계정은 리소스와 요금을 담는 건물이다. Organizations로 건물을 묶고, Identity Center로 사람마다 여러 건물에 들어가는 사원증을 만든다. 사원증으로 들어가는 것은 사실 그 건물의 IAM 역할을 임시로 맡는 것이다.**
> 관련: [ADR-012](../02-decision-log.md#adr-012) · [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md) · [계정 설정 일지](../worklog/2026-12-23-aws-account-setup.md) · [Phase 0 학습 가이드 1](../study/phase0-study-guide.md#1-aws-계정-구조)

## 왜 필요한가
- root나 액세스 키를 공유하면 누가 무엇을 했는지 알 수 없고, 사람이 빠질 때 모든 키를 바꿔야 한다.
- 결제를 담당하는 계정과 리소스를 만드는 계정을 나누면, 리소스 쪽 사고가 결제·조직 관리로 번지지 않는다.

## 핵심
### 세 가지 "계정"
| | 범위 | 자격 증명 | 우리 프로젝트 |
|---|---|---|---|
| AWS 계정 (+ root 사용자) | 건물 하나 | 이메일 + 비밀번호 (+ MFA) | 관리 계정 `snowkwon`, 멤버 계정 `awsproject-dev` |
| IAM 사용자 | 건물 하나의 열쇠 | 비밀번호, **영구 액세스 키** | 만들지 않음 |
| Identity Center 사용자 | 조직 전체 사원증 | 포털 로그인 + MFA → **임시** 자격 증명 | 나, 팀원 |

### 권한이 연결되는 길
```text
사용자 ──속함──▶ 그룹 awsproject-admins
                     │ 할당 (그룹 × 권한 세트 × 계정)
                     ▼
   권한 세트 AdministratorAccess (세션 8시간)
                     │ 할당하는 순간 대상 계정에 자동 생성
                     ▼
   awsproject-dev 안의 IAM 역할 AWSReservedSSO_AdministratorAccess_xxxx
                     │ 로그인 = 이 역할을 맡음
                     ▼
   arn:aws:sts::<ACCOUNT_ID>:assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/snowkwon
```
- 사람에게 권한을 직접 주지 않고 **그룹**에 준다. 팀원이 늘어도 그룹에 넣기만 하면 된다.
- `AWSReservedSSO_*` 역할은 Identity Center가 관리한다. IAM 콘솔에서 직접 고치지 않는다 (확인 필요: 직접 고쳤을 때의 동작은 시험해 보지 않았다).

### 조직 용어
- **Root**: 조직 트리 최상위 폴더. root 사용자와 무관하다.
- **OU**: 계정을 묶는 폴더. SCP(조직 정책)를 OU 단위로 걸 수 있다. 지금은 계정이 2개라 OU를 만들지 않았다.
- **관리 계정**: 조직을 만든 계정. 결제를 모두 받고, 예산을 여기서 만들면 조직 전체를 합산한다.

### 글로벌 vs 리전
- 글로벌: IAM, Organizations, Billing → 콘솔 리전 표시가 "글로벌"로 잠긴다.
- 리전: Identity Center → 처음 켠 리전(서울)에 인스턴스가 생긴다. 우리는 단일 리전을 골랐다 (다중 리전은 2인 실습에 과함, ADR-012).

## 이 프로젝트에서 어디에 썼나
- 리소스는 전부 `awsproject-dev`에만 있다. 관리 계정에는 권한 세트를 할당하지 않았다.
- CLI: `aws configure sso` → 프로필 `awsproject` (두 사람 모두 같은 이름) → `Makefile`의 `AWS_PROFILE ?= awsproject`
- 이메일 하나 = 계정 하나라서, 계정을 더 만들 때는 Gmail `+` 별칭으로 구분한다. 닫은 계정의 이메일도 재사용할 수 없다.

## 흔한 오해
- **"팀원 계정을 조직에 초대하면 같이 쓸 수 있다"** → 요금만 합쳐진다. 필요한 건 Identity Center 사용자다.
- **"무료 플랜이라도 조직을 만들면 다 된다"** → 우리 경우 계정 **등록 절차**가 끝나지 않아 Identity Center와 CloudShell이 막혔다 (TS-001). 조직 생성만으로 풀리지 않았다.
- **"보이는 계정 목록 = 조직의 계정"** → 콘솔 멀티 세션 화면일 수 있다.
- **"Identity Center로 바꿨으니 최소 권한이다"** → 로그인 방식이 안전해졌을 뿐, 권한 세트는 AdministratorAccess로 넓다. 실무라면 작업별 권한 세트로 나눈다.

## 스스로 설명해 보기
- 팀원이 그만두면 무엇을 하면 되나? IAM 사용자 + 키 방식이었다면?
- 관리 계정에서 예산을 만든 것과, 멤버 계정에서 만드는 것의 차이는?
