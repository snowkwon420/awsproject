---
title: "TS-001-free-plan-blocks-identity-center"
type: troubleshooting
status: resolved   # open | resolved | workaround
phase: 0
tags:
  - troubleshooting
  - eks
  - aws-account
date: 2026-12-23
---

# TS-001 · Identity Center를 열면 "Complete your account setup" (무료 플랜 제한)

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-22 ~ 2026-12-23 |
| 단계 | Phase 0 · AWS 계정 준비 (Organizations, IAM Identity Center) |
| 영향 | Identity Center를 활성화할 수 없음 → 팀원과 내 로그인 사용자를 만들 수 없음 |
| 소요 시간 | 약 2일 (2026-12-22 ~ 23) |
| 관련 작업 일지 | (Phase 0 작업 일지에 연결 예정) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: 관리 계정(root)에서 Organizations를 만들고 멤버 계정 `awsproject-dev`를 만든 뒤, 서울 리전 IAM Identity Center 콘솔에 들어감
- 기대한 결과: Identity Center **활성화** 화면
- 실제 결과: 계정 설정 미완료 / 무료 플랜 제한 안내 페이지

```text
Complete your account setup

Thanks for signing up for Amazon Web Services. If we have directed you to this page, then you have either not finished registering, or your account is currently on free plan.
Account setup checklist

    Provided all required information during sign-up. This includes adding a payment method, completing identity verification, and selecting a support plan.
    Responded to any additional information we have requested by email. Check your spam and junk email folders to make sure you have not missed any such requests.
    Verified your payment method. We might temporarily hold up to $1 USD (or an equivalent amount in local currency) as a pending transaction for 3-5 days to verify your identity. This is an authorization, and you might need to contact your payment provider to approve it. To review or update your payment information, go to Payment Preferences.

It might take up to 24 hours to fully activate your AWS services. If you can't access your services after that time, contact support.
Complete your AWS registration
Free account plan access limitations

Free account plans have limited access to certain services and features. Upgrade your account plan to remove limitations. Learn more .
Upgrade plan
```

## 🔍 원인 분석
| # | 가설 | 확인 방법 | 결과 |
|---|---|---|---|
| 1 | 조직을 만들면 유료 플랜으로 자동 전환된다 (AWS Free Tier FAQ) | 조직 생성 후 Identity Center 접속 | ❌ 여전히 무료 플랜 안내가 나옴 |
| 2 | 업그레이드 버튼이 콘솔 홈에 있다 | 콘솔 홈, Billing 화면에서 찾아봄 | ❌ 찾지 못함. 새 가입 방식 계정은 `https://settings.aws.com` → Billing → Upgrade 에 있음 (AWS Account Management 문서) |
| 3 | 화면의 "2개 계정"이 조직의 계정 목록이다 | 다시 확인 | ❌ 콘솔 **멀티 세션 선택 화면**이었음 (snowkwon, 따로 가입한 EKS project 계정) |
| 4 | 안내 페이지의 **Upgrade plan** 버튼으로 업그레이드할 수 있다 | 버튼 클릭 | ❌ 콘솔 홈으로 이동. Identity Center → 세션 선택 → 콘솔 홈이 반복됨 |
| 5 | CloudShell에서 `aws freetier` CLI로 상태를 확인하고 업그레이드할 수 있다 | 시크릿 창에서 root로 CloudShell 실행 | ❌ CloudShell도 시작되지 않음 (아래 원문) |

| 6 | 결제 수단이 없거나 인증되지 않았다 | Billing → 결제 기본 설정 | ❌ 카드 등록돼 있음 |
| 7 | `settings.aws.com` → Billing → Upgrade로 업그레이드할 수 있다 (AWS 문서 경로) | 접속 | ❌ Billing 화면에 Upgrade / Get started 없음 |

→ 콘솔에서 사용자가 직접 풀 수 있는 경로를 모두 시도함. AWS Support(Account and billing) 문의로 전환

| 8 | 다른 독립 계정(`EKS project`, snowbiz420)을 새 관리 계정으로 쓰면 된다 | 그 계정에서 Identity Center 접속 → "고급 기능" 설정 요구 → 이메일 인증 후 설정 | ❌ 아래 에러 |

```text
Unable to assign the email address provided to the specified account.
```
- 가설: 입력한 이메일이 이미 다른 AWS 계정(root 또는 멤버 계정)에 묶여 있다. AWS는 이메일 하나에 계정 하나만 허용한다 (미확인. 다른 경로로 해결되어 검증하지 않음)

| 9 | 원래 계정(snowkwon)의 **계정 등록(registration)이 끝나지 않았다** | snowkwon root로 "고급 기능" 등록 절차를 끝까지 진행 | ✅ 등록을 마치자 Identity Center에 들어가짐 |

```text
환경을 생성할 수 없습니다. 다시 시도하려면 브라우저를 새로 고치거나 작업, 다시 시작을 선택하여 다시 시작하십시오.
```

**근본 원인**: snowkwon 계정의 **가입 등록 절차가 끝나지 않은 상태**였다. 안내 페이지 첫 줄의 "you have either not finished registering, or your account is currently on free plan" 중 앞부분이 원인이었다. 등록을 마치기 전에는 Identity Center와 CloudShell 같은 서비스가 제한되고, Upgrade 버튼도 콘솔 홈으로만 이동했다.

**돌아보면**: 에러 페이지 첫 문장에 원인 후보가 두 개(등록 미완료 / 무료 플랜) 적혀 있었는데, "무료 플랜" 쪽만 파고드느라 시간이 걸렸다. 체크리스트 항목(가입 정보, 이메일 요청, 결제 수단 인증)을 처음부터 하나씩 확인했으면 더 빨랐다.

## ✅ 해결
- snowkwon root로 로그인 → 계정 등록(고급 기능 설정, 이메일 인증) 절차를 끝까지 완료 → Identity Center 서울 리전 접속 성공

- 해결 확인 방법: Identity Center 콘솔에서 **인스턴스 구성 선택(활성화)** 화면이 열림

## 🛡 재발 방지
- Phase 0 체크리스트 맨 앞에 "계정 플랜 확인 및 유료 업그레이드"를 추가할 예정 (팀원 온보딩 문서에도)
- 업그레이드 직후 예산 알림(zero-spend, 월 $50)을 먼저 설정함

## 📚 배운 점
- **에러 페이지의 원인 후보를 모두 체크리스트로 만들어 하나씩 지운다.** 처음 떠오른 가설 하나에만 매달리지 않는다
- AWS 무료 플랜과 유료 플랜의 차이, 업그레이드는 되돌릴 수 없음
- AWS 이메일은 계정 하나에만 묶이고, 닫은 계정의 이메일도 재사용할 수 없다 (Gmail `+` 별칭으로 구분)
- 글로벌 서비스(Organizations, IAM, Billing)는 리전이 "글로벌"로 고정된다. Identity Center는 리전 서비스
- 콘솔 멀티 세션: 한 브라우저에서 여러 계정에 동시에 로그인할 수 있어서, 화면에 보이는 "계정 목록"이 무엇의 목록인지 확인해야 한다
