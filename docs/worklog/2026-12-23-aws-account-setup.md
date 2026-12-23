---
title: "2026-12-23-aws-account-setup"
type: worklog
phase: 0
author: snowkwon
tags:
  - worklog
  - eks
  - aws-account
date: 2026-12-23
---

# 2026-12-22 ~ 23 · Phase 0-1: AWS 계정 구조와 SSO 로그인

## 🎯 목표
- 팀원과 함께 쓸 AWS 계정 구조 만들기 (root 공유 없이 사람마다 로그인)
- 터미널에서 임시 자격 증명으로 AWS에 접속하기

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 협업 방식 결정 | ✅ 환경 1개 공유, 역할은 인프라 / 플랫폼으로 나눔 |
| AWS Organizations 생성 | ✅ 관리 계정 `snowkwon` + 멤버 계정 `awsproject-dev` |
| 예산 알림 (관리 계정 콘솔) | ✅ `zero-spend`, `awsproject-monthly`($50, 수신자 2명) |
| IAM Identity Center 활성화 | ✅ 서울, 단일 리전, 조직 인스턴스. 무료 플랜/등록 미완료로 2일간 막힘 → [TS-001](../troubleshooting/TS-001-free-plan-blocks-identity-center.md) |
| 그룹, 사용자, 권한 세트, 계정 할당 | ✅ `awsproject-admins` → `AdministratorAccess`(8시간) → `awsproject-dev` |
| 포털 로그인 + MFA | ✅ 나 / ⬜ 팀원 |
| CLI 연결 | ✅ `aws configure sso` → 프로필 `awsproject` |
| 도구 설치 | ✅ kubectl 1.38 (brew), tflint 0.66 (Homebrew에 없어서 GitHub 릴리스 + 체크섬 확인) / ⬜ Docker (sudo 필요 → 직접 설치) |
| GitHub | ✅ public 레포 생성 + push, `main` 보호(PR·리뷰 1명·force push 금지), 샘플 앱 fork |
| provider lock | ✅ darwin_arm64, linux_amd64/arm64, windows_amd64 해시 추가 (팀원 WSL 환경 대비) |
| 문서 반영 | ✅ ADR-012, Makefile에 `AWS_PROFILE ?= awsproject`, bootstrap에서 Budgets 제거 |

확인 결과 (계정 ID 가림):
```text
$ aws sts get-caller-identity --query Arn --output text
arn:aws:sts::<ACCOUNT_ID>:assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/snowkwon
```

## 📚 배운 것
- **brew 명령 한 줄에 없는 패키지가 섞이면** 나머지 패키지도 설치되지 않는다 (tflint 때문에 kubectl도 실패). 설치 후 `--version`으로 꼭 확인한다.
- **`.terraform.lock.hcl`은 플랫폼별 해시**를 담는다. 팀원이 다른 OS면 `terraform providers lock -platform=...`으로 해시를 미리 넣어 둔다.
- **AWS에서 "계정"의 세 가지 뜻**: AWS 계정(리소스와 요금을 담는 건물), IAM 사용자(그 건물 하나의 열쇠), Identity Center 사용자(여러 건물에 들어가는 사원증).
- **팀원 초대 ≠ 계정 초대**: 팀원의 AWS 계정을 조직에 초대하면 그 계정의 요금만 내가 내게 된다. 우리 환경에 들어오게 하려면 Identity Center 사용자를 만들어야 한다.
- **Organizations의 "Root"는 root 사용자가 아니다**: 조직 트리의 최상위 폴더 이름이다.
- **글로벌 서비스 vs 리전 서비스**: Organizations, IAM, Billing은 리전이 "글로벌"로 잠긴다. Identity Center는 리전 서비스라 처음 켠 리전에 고정된다.
- **권한 세트 → IAM 역할**: 권한 세트를 계정에 할당하면 그 계정에 `AWSReservedSSO_*` 역할이 자동으로 생기고, 로그인은 그 역할을 맡는 것이다.
- **예산은 경고일 뿐 차단하지 않는다**: 관리 계정의 예산은 조직 전체 비용을 합산해서 본다.
- **이메일 하나 = AWS 계정 하나**: 닫은 계정의 이메일도 재사용할 수 없다. Gmail `+` 별칭으로 구분한다.
- **콘솔 멀티 세션**: 한 브라우저에서 여러 계정에 로그인할 수 있어서, 보이는 "계정 목록"이 조직 목록인지 세션 목록인지 확인해야 한다.

## 🚨 문제와 해결
- [TS-001 Identity Center를 열면 "Complete your account setup"](../troubleshooting/TS-001-free-plan-blocks-identity-center.md): 9개 가설을 거쳐 원인을 찾았다. 계정 등록 절차가 끝나지 않은 상태였다.
- 내가 착각한 것: 따로 가입했던 계정(`EKS project`)을 조직의 멤버 계정으로 오해함 → 멀티 세션 화면이었다.

## 💰 리소스 상태와 비용
- AWS 리소스 없음 ($0). 예산 알림 2개 설정됨
- 정리할 것: 따로 가입한 독립 계정 `EKS project`(이 프로젝트에서 안 씀, 비어 있음)

## ⏭ 다음 할 일
- [ ] 팀원: 초대 수락, MFA, `aws configure sso` (프로필 `awsproject`)
- [ ] Docker Desktop 설치 (별도 터미널, sudo)
- [ ] 팀원 GitHub 초대, 팀원 온보딩 문서와 `CLAUDE.md`
- [ ] 0-4 bootstrap 구현과 apply
- [ ] `EKS project` 독립 계정 정리 여부 결정
