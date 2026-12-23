---
title: "terraform-layers-and-backend"
type: concept
phase: 1
tags:
  - concept
  - terraform
updated: 2026-12-19
---

# Terraform 레이어, remote_state, partial backend

> 한 줄: **state를 레이어별로 나누고(S3에 따로 저장), 레이어 사이 값은 outputs와 `terraform_remote_state`로 주고받는다. backend 설정은 비워 두고 `init` 때 주입한다.**
> 관련: [ADR-001](../02-decision-log.md#adr-001) · [04-interface-contract](../04-interface-contract.md) · [01-phase1-architecture](../01-phase1-architecture.md) §12 · 기초는 [phase1-concepts](phase1-concepts.md) §8

## 왜 필요한가
- state는 "Terraform이 무엇을 만들었는지" 적은 장부다. 하나에 다 넣으면:
  - VPC만 남기고 EKS만 지우는 일이 어렵다 (`-target`은 임시방편)
  - plan/apply 한 번이 모든 리소스를 건드려 느리고 위험하다
- 이 프로젝트는 비용 때문에 bootstrap만 상시 유지하고 나머지는 자주 올리고 내린다 → 나누는 편이 맞다.

## 핵심
### 1) 레이어와 state 위치
| 레이어 | state 위치 |
|---|---|
| bootstrap | 처음에는 **local**로 만들고(state 버킷 자체를 만드는 레이어라서), 첫 apply 뒤 `-migrate-state`로 S3 `bootstrap/terraform.tfstate`로 옮겼다 ([ADR-013](../02-decision-log.md)) |
| 10-network ~ 40-platform | `s3://awsproject-tfstate-<account_id>/<layer>/terraform.tfstate` |

### 2) `terraform_remote_state`
- 상대 레이어의 state를 읽어 **outputs만** 꺼내 쓰는 data source.
- 예 (20-eks): `data.terraform_remote_state.network.outputs.private_subnet_ids`
- 상대가 output 이름을 바꾸면 내 코드가 깨진다 → 이름을 [계약 문서](../04-interface-contract.md)로 고정한 이유.

### 3) partial backend configuration
```hcl
# versions.tf
backend "s3" {}   # 일부러 비워 둠
```
```bash
# Makefile init-% 가 실제로 하는 일
terraform init -reconfigure \
  -backend-config=../backend.hcl \                  # bucket, region, use_lockfile, encrypt
  -backend-config="key=20-eks/terraform.tfstate"    # 레이어마다 다른 key
```
- backend 블록은 `init` 시점에 읽혀서 **변수(`var.*`), local, data source를 쓸 수 없다.**
- 버킷 이름에 계정 ID가 들어가므로 Git에 고정하지 않는다 → `make backend`가 `backend.hcl.example`에서 `backend.hcl`(gitignore)을 만든다.
- `-reconfigure`: 이전 init의 backend 설정을 무시하고 새로 설정한다 (레이어를 오가며 init할 때 꼬이지 않게).

### 4) `use_lockfile = true`
- 두 사람이 동시에 apply하면 state가 깨진다. 예전에는 DynamoDB 테이블로 락을 걸었지만, Terraform 1.10부터 S3 backend가 **S3에 `.tflock` 파일을 만들어** 직접 락을 건다. 이 프로젝트는 DynamoDB 락 테이블을 만들지 않는다.

## 이 프로젝트에서 어디에 썼나
- `terraform/*/versions.tf`의 빈 backend 블록, `terraform/backend.hcl.example`, `Makefile`의 `backend`, `init-%`
- `terraform/20-eks/remote_state.tf`(network 읽음), `30-data`(network, eks), `40-platform`(현재 eks만, 계약에 따라 network·data 추가 예정)
- 의존 순서: 올릴 때 bootstrap → 10 → 20 → 30 → 40, 내릴 때 역순

## 흔한 오해
- **"remote_state의 `config`에도 변수를 못 쓴다"** → 쓸 수 있다. `remote_state.tf`는 backend가 아니라 일반 data source라 plan 때 계산된다. 그래서 `${data.aws_caller_identity.current.account_id}`로 버킷 이름을 만든다. 변수를 못 쓰는 건 **backend 블록**뿐이다.
- **"remote_state는 outputs만 보니까 안전하다"** → 코드에서는 outputs만 보이지만, 읽으려면 상대 state 파일 전체를 읽을 권한이 필요하다. state에는 비밀번호 같은 민감한 값이 들어 있을 수 있다.
- **"`terraform init -backend=false`면 아무것도 안 한다"** → provider와 모듈은 받는다. backend(S3)에만 접속하지 않는다. 그래서 AWS 자격 증명 없이도 `validate`까지 할 수 있다.
- **"레이어를 나누면 의존성은 Terraform이 알아서 처리한다"** → 레이어 *안*의 순서만 알아서 한다. 레이어 *사이* 순서는 Makefile(사람)이 지킨다.

## 스스로 설명해 보기
- 10-network를 지우지 않은 채 20-eks만 destroy하고 다시 apply할 수 있는가? 반대로 10-network만 먼저 지우면 무슨 일이 생기나?
- `make -n init-30-data` 출력을 보고 각 옵션의 뜻을 말해 보기
