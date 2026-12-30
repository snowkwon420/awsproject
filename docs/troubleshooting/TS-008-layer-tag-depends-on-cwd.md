---
title: "TS-008-layer-tag-depends-on-cwd"
type: troubleshooting
status: resolved
phase: 2
tags:
  - troubleshooting
  - terraform
  - tags
date: 2026-12-29
---

# TS-008 · `terraform -chdir`로 plan하면 모든 리소스의 Layer 태그가 바뀌고 blue 노드 롤링 교체가 잡힘

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-29 (Phase 2 리허설, green 추가 plan) |
| 영향 | 그대로 apply했다면 blue launch template 새 버전 → **blue 노드 3대 롤링 교체** (리허설 의도와 다른 변경) |

## 🚨 문제 상황
레포 최상위에서 `terraform -chdir=terraform/20-eks plan`을 실행 → 기대 `7 to add` 대신:

```text
Plan: 7 to add, 25 to change, 0 to destroy.
  ~ tags_all = { ~ "Layer" = "20-eks" -> "awsproject" }
  ~ launch_template { ~ version = "1" -> (known after apply) }   # blue 노드 그룹
```

## 🔍 원인
provider `default_tags`의 `Layer = basename(path.cwd)`. `make`는 `cd terraform/20-eks && terraform ...`이라 `20-eks`가 되지만, `-chdir`는 `path.cwd`를 바꾸지 않아 실행한 폴더 이름(`awsproject`)이 들어갔다. 태그는 노드 그룹 launch template에도 들어가서 새 LT 버전 → 노드 교체로 이어진다.

## ✅ 대응
- 즉시: plan 파일을 지우고 해당 폴더 안에서 다시 plan → `7 to add, 0 to change` 확인 후 apply
- 근본: 레이어마다 `Layer` 값을 문자열로 고정 (2026-12-30, `terraform/<layer>/versions.tf`). `make`로 실행했을 때와 같은 값이라 기존 리소스에 diff가 없다

## 📚 배운 점
- **apply 전에 plan을 읽는 습관이 노드 교체 사고를 막았다** (런북 §5 "허용 목록 밖의 변경은 멈춘다")
- 실행 환경(폴더, 프로필, 셸)에 따라 값이 달라지는 설정은 IaC에 넣지 않는다 (TS-002와 같은 계열)
