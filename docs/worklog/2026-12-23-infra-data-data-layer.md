---
title: "2026-12-23-infra-data-data-layer"
type: worklog
phase: 1
author: infra-data
tags:
  - worklog
  - eks
  - terraform
  - rds
  - elasticache
  - amazon-mq   # B안 이전, ADR-014로 제거 (MQ 검토 기록이 남아 있어 태그는 유지)
date: 2026-12-23
---

# 2026-12-23 · Wave 1: 30-data 레이어 코드 작성 (infra-data)

## 🎯 목표
- `terraform/30-data`의 TODO 구현: 데이터 SG ~~4개~~ 3개, RDS 2개, DynamoDB, ElastiCache Valkey, ~~Amazon MQ~~, Secrets Manager ~~3개~~ 2개, carts DynamoDB 정책 (취소선: B안 이전, ADR-014로 제거)
- outputs를 계약(`docs/04-interface-contract.md` §2) 이름과 형식(포트 포함)으로 만든다
- apply는 하지 않는다. 10-network/20-eks state가 아직 없어 `plan`도 불가 → `init -backend=false` + `validate` + `tflint`까지

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 서울 리전 사양 확인 (읽기 전용 `aws rds/elasticache/mq/pricing` 조회) | ✅ RDS·Valkey 사양은 계획대로 가능 / ❌ **RabbitMQ `mq.t3.micro`는 주문 불가** (아래 🚨) |
| 파일 구성 | ✅ `main.tf`(locals) / `security_groups.tf` / `rds.tf` / `dynamodb.tf` / `elasticache.tf` / `mq.tf` / `secrets.tf` / `outputs.tf` |
| SG ~~4개~~ 3개 | ✅ `retail-{mysql,postgres,valkey}` (~~`retail-mq`~~: B안 이전, ADR-014로 제거), 인바운드는 20-eks `node_security_group_id`에서 오는 해당 포트만 (`aws_vpc_security_group_ingress_rule` + SG 참조), egress 없음 |
| RDS | ✅ `retail-catalog`(MySQL 8.4) / `retail-orders`(PostgreSQL 16), `db.t4g.micro`, gp3 20GiB, 암호화, `multi_az = var.multi_az`, 백업 1일, `skip_final_snapshot`, 삭제 보호 끔, **연장 지원 비활성화** |
| DynamoDB | ✅ `retail-carts`, On-Demand, PK `id`, GSI `idx_global_customerId`(`customerId`, ALL) |
| carts 정책 | ✅ `aws_iam_role_policy` → 20-eks `carts_role_name`. 테이블에 Get/Put/Update/DeleteItem, 인덱스에 Query만 |
| ElastiCache | ✅ `retail-checkout` replication group, Valkey 8.2, `cache.t4g.micro` × 1 (multi_az면 2 + 자동 장애 조치), TLS 끔, 저장 암호화 켬, 스냅샷 없음 |
| Amazon MQ | ~~`retail-orders-mq`, RabbitMQ 4.2, 인스턴스 타입은 기본값 없는 변수~~ → **사용자 결정(B안)으로 제거** (아래 섹션) |
| Secrets | ✅ `retail/{catalog-db,orders-db}`, JSON `{"username","password"}`, `recovery_window_in_days = 0` (처음엔 `retail/orders-mq`까지 3개 → B안으로 제거) |
| outputs | ✅ 계약 5개: `catalog_db_endpoint`(host:3306), `orders_db_endpoint`(host:5432), `carts_table_name`, `checkout_redis_endpoint`(host:6379), `secret_names`(`catalog_db`, `orders_db`) |
| 기타 | ✅ `random` provider 추가 + 4개 플랫폼 lock 해시, `.tflint.hcl`(bootstrap과 동일) |

## ✅ 사용자 결정: B안 → MQ 제거
- 결정: Amazon MQ를 쓰지 않고 **RabbitMQ를 클러스터 안에서 운영**한다 (orders 차트 `rabbitmq.create: true`). ADR-014, 계약 `docs/04-interface-contract.md` §2 갱신 (main `20b18dd`)
- 이유: 서울 RabbitMQ 최소 사양 `mq.m7g.medium`이 월 ~$123(계획의 약 5배). 이 프로젝트의 검증 대상은 클러스터·배포 무중단이지 브로커 장애 조치가 아니다
- 30-data에서 지운 것:
  | 무엇 | 파일 |
  |---|---|
  | `aws_mq_broker.orders` | `mq.tf` 삭제 |
  | `retail-mq` SG와 5671 인바운드 규칙 | `main.tf`의 `data_ports`에서 `mq` 키 제거 |
  | `retail/orders-mq` 시크릿과 그 `random_password` | `secrets.tf`의 `credentials`에서 `orders_mq` 제거 |
  | `orders_mq_endpoint` output | `outputs.tf` |
  | `mq_host_instance_type` 변수, `terraform.tfvars.example` | `variables.tf`, 파일 삭제 |
- 결과: 30-data의 변수는 `project`, `region`, `multi_az` 3개뿐이고 모두 기본값이 있다 → `make 30-data`(`apply -auto-approve`)가 입력을 기다리며 멈추지 않는다. tfvars 파일도 필요 없다
- 비밀번호 문자 집합은 그대로 둔다 (MQ 제약이 빠져도 RDS 제약 + URL·셸 안전 문자 기준으로 여전히 유효)
- 남는 트레이드오프 (ADR-014): 클러스터 안 RabbitMQ는 5672 평문이고, Spot 회수나 노드 교체 때 브로커 파드가 재시작되면 메시지가 유실될 수 있다. Phase 2 무중단 측정 때 orders 이벤트 유실 여부를 따로 본다 (reliability)
- 다시 검증:
  ```text
  $ git rebase main                       # 충돌 없음
  $ terraform fmt -check -diff            # 변경 없음
  $ terraform validate
  Success! The configuration is valid.
  $ tflint                                # exit 0
  ```

검증 결과:
```text
$ terraform fmt -check -diff            # 변경 없음
$ terraform init -backend=false && terraform validate
Success! The configuration is valid.
$ terraform providers lock -platform=darwin_arm64 -platform=linux_amd64 -platform=linux_arm64 -platform=windows_amd64
# aws 6.75.0, random 3.9.1
$ tflint --init && tflint
# 경고 없음 (exit 0)
```

### 사양 조회 결과 (서울, 2026-12-23)
```text
# RDS db.t4g.micro 주문 가능 버전 (describe-orderable-db-instance-options)
mysql   : 8.0.46, 8.4.5 ~ 8.4.13, 9.7.4          (default-only: 8.4.13)
postgres: ... 16.11 ~ 16.16, 17.x, 18.1 ~ 18.7   (default-only: 18.3)

# 표준 지원 종료일 (describe-db-major-engine-versions)
mysql 8.0  standard ~2026-07-31, extended 2026-08-01 ~ 2029-07-31   ← 이미 연장 지원 구간
mysql 8.4  standard ~2029-07-31
postgres 16 standard ~2029-02-28

# ElastiCache Valkey (describe-cache-engine-versions --engine valkey)
7.2, 8.0, 8.1, 8.2, 9.0, 9.1, 9.2   (default: 9.2), cache.t4g.micro valkey 제공됨

# Amazon MQ (describe-broker-instance-options --host-instance-type mq.t3.micro)
ACTIVEMQ  SINGLE_INSTANCE  5.19        ← RabbitMQ 행이 없다
# RabbitMQ 주문 가능 최소 타입: mq.m7g.medium (4.3, 4.2, 3.13), mq.m5.* 는 3.13만
```

### 고른 버전과 이유
| 대상 | 버전/사양 | 이유 |
|---|---|---|
| RDS MySQL (catalog) | `8.4` (메이저만), `db.t4g.micro`, gp3 20GiB | 설계는 "8.x". **8.0은 2026-07-31에 표준 지원이 끝나 지금 만들면 연장 지원 요금이 붙는다.** 8.4는 LTS이고 2029-07까지 표준 지원. 9.7은 Innovation 릴리스라 지원 주기가 짧다 |
| RDS PostgreSQL (orders) | `16` (메이저만), `db.t4g.micro`, gp3 20GiB | 설계 §7(16.x)과 upstream 차트 이미지(postgres 16.1)에 맞춤. 2029-02까지 표준 지원 |
| ElastiCache | Valkey `8.2`, `cache.t4g.micro` × 1 | 기본값 9.2보다 한 메이저 낮은 최신. checkout은 기본 명령만 써서 9.x의 신기능(검색, 내구성 모드)이 필요 없다. 프로젝트의 "N-1" 원칙(EKS 버전과 같음) |
| ~~Amazon MQ~~ | ~~RabbitMQ `4.2`, `mq.m7g.medium`~~ | B안(ADR-014)으로 제거. 당시 판단: 4.3이 최신, 4.2는 N-1 |
| DynamoDB | On-Demand | 요청이 거의 없는 실습 환경에서 가장 쌈 |
| random provider | `~> 3.9` (lock 3.9.1) | Registry 최신 |
| AWS provider | `~> 6.0` (lock 6.75.0) | 계약 §5, 다른 레이어와 같음 |

### 판단한 것
- **엔진 버전은 메이저만 적는다** (`"8.4"`, `"16"`): `auto_minor_version_upgrade = true`인데 `"8.4.13"`처럼 마이너까지 적으면, RDS가 마이너를 올린 뒤 plan이 "8.4.14 → 8.4.13" 다운그레이드를 시도해 에러가 난다. 메이저만 적으면 provider가 실제 버전(`engine_version_actual`)과 접두사로 비교해 diff를 만들지 않는다. 실제 마이너는 apply 후 기록한다.
- **`engine_lifecycle_support = "open-source-rds-extended-support-disabled"`**: RDS는 기본으로 표준 지원이 끝난 버전을 연장 지원(유료)으로 넘긴다. 실습 환경에서 모르고 요금이 붙는 것을 막는다. 대신 지원이 끝나면 다음 메이저로 자동 업그레이드된다.
- **RDS 관리형 비밀번호(`manage_master_user_password`)를 쓰지 않은 이유**: RDS가 만드는 시크릿은 이름이 `rds!db-...`로 정해져 계약의 `retail/catalog-db` 이름을 쓸 수 없고, 값에 엔드포인트가 없는 같은 JSON이지만 ESO 경로 규칙(`retail/*`)과 맞지 않는다. (MQ 제거 전에는 MQ 비밀번호도 직접 만들어야 해서 같은 방식으로 맞췄다.)
- **비밀번호 문자 집합** `!#*()-_+[]{}<>?`, 32자, 종류별 최소 개수:
  | 엔진 | 제약 |
  |---|---|
  | RDS MySQL | 8~41자, `/` `'` `"` `@` 공백 금지 |
  | RDS PostgreSQL | 8~128자, 같은 문자 금지 |
  | (제거 전) Amazon MQ RabbitMQ | 12~250자, `,` `:` `=` 금지, 서로 다른 문자 4개 이상 |
  | 추가로 뺀 것 | `%`(URL 인코딩), `$` `` ` `` `\`(셸), `&` `;`(URL 쿼리) |
- **ElastiCache를 `aws_elasticache_cluster`가 아닌 `aws_elasticache_replication_group`(노드 1개)으로**: Valkey는 replication group API가 표준 경로이고, `var.multi_az`를 켜면 `num_cache_clusters`만 2로 늘리면 된다. 요금은 노드 수로만 매겨져 같다. ElastiCache는 RDS의 DB 서브넷 그룹을 쓸 수 없어 `retail-checkout` 서브넷 그룹을 따로 만들었다 (같은 database 서브넷).
- **Valkey 저장 시 암호화 켬**: 추가 비용이 없다. 전송 암호화는 차트 기본값(`tls: false`)에 맞춰 끈다.
- **carts 권한**: upstream `DynamoDBCartService.java`를 확인해 실제로 쓰는 연산만 넣었다 (`getItem`, `putItem`, `updateItem`, `deleteItem`, 인덱스 `query`). 차트는 `createTable: false`로 둘 것이므로 `CreateTable`/`DeleteTable`(앱은 `createTable=true`이면 테이블을 지우고 다시 만든다!)은 주지 않는다. `DescribeTable`도 코드상 필요 없어 뺐다. 기동 시 `AccessDenied`가 나면 그때 추가한다.
- **정책은 30-data에서 붙인다**: 역할은 20-eks, 테이블은 30-data에 있다. 테이블 ARN을 아는 쪽이 `aws_iam_role_policy`(인라인)로 붙이면 테이블과 정책을 같이 만들고 지운다.
- **SG egress 없음**: `aws_security_group`에 egress 블록이 없으면 Terraform이 기본 allow-all egress를 지운다. SG는 stateful이라 응답 트래픽은 egress 규칙 없이 나간다.
- **PostgreSQL TLS**: 기본 파라미터 그룹 `postgres16`은 `rds.force_ssl = 1`. JDBC 기본 `sslmode=prefer`라 TLS로 붙을 것으로 예상하지만 apply 후 확인한다. MySQL 8.4 기본값은 `require_secure_transport` 미설정(=OFF), `authentication_policy = *:caching_sha2_password`.

## 📚 배운 것 (개념 후보)
- **RDS 표준 지원 vs 연장 지원**: 커뮤니티 EOL 뒤에도 RDS는 최대 3년 유료로 패치를 준다. 새로 만들 때 이미 연장 지원 구간인 버전을 고르면 첫날부터 vCPU 시간당 요금이 붙는다. `engine_lifecycle_support`로 끌 수 있다. (EKS 연장 지원 금지 규칙과 같은 맥락)
- **"리전에서 제공되는가"는 가격표가 아니라 주문 가능 옵션 API로 확인한다**: Pricing API에는 RabbitMQ `t3.micro` 가격($0.0338/h)이 아직 있지만 `describe-broker-instance-options`에는 없다. 가격표에 있다고 만들 수 있는 게 아니다.
- **엔진 버전 고정 수준과 drift**: 자동 마이너 업그레이드를 켜면 Terraform에는 메이저만 적는다. 정확히 고정하고 싶으면 자동 업그레이드를 끄고 직접 올린다 (둘 중 하나).
- **SG 참조 규칙**: 출발지를 CIDR 대신 SG ID로 주면 "그 SG가 붙은 ENI"에서 오는 트래픽만 허용한다. 노드가 교체되어 IP가 바뀌어도 규칙을 고칠 필요가 없다.
- **`random_password`와 state**: 결과값이 state에 평문으로 남는다 → state 버킷 암호화·접근 제한이 중요한 이유. Terraform 1.11+의 ephemeral 리소스와 write-only 인자(`password_wo`, `secret_string_wo`)를 쓰면 state에 남기지 않을 수 있다 (계약 버전이 `>= 1.10`이라 이번엔 쓰지 않음 → ADR 후보).
- **Amazon MQ RabbitMQ 사용자**: 브로커 생성 때 관리자 1명만 API로 만든다. 이후 Terraform에서 비밀번호를 바꿔도 RabbitMQ 안에는 반영되지 않는다 (사용자 관리는 RabbitMQ 관리 API 몫).
- **IAM 최소 권한을 앱 코드에서 뽑기**: 문서나 `dynamodb:*` 대신 SDK 호출(`table.getItem` 등)을 보고 액션 목록을 만든다. GSI 쿼리는 `table/<name>/index/<index>` ARN이 따로 필요하다.

## 🚨 문제와 해결
- [TS-draft-infra-data-mq-t3-micro-rabbitmq-unavailable](../troubleshooting/TS-draft-infra-data-mq-t3-micro-rabbitmq-unavailable.md): 서울(그리고 us-east-1)에서 RabbitMQ용 `mq.t3.micro`가 주문 불가. 최소 `mq.m7g.medium`. → **사용자가 B안(클러스터 안 RabbitMQ) 선택, ADR-014. 30-data에서 MQ 제거** (위 "사용자 결정" 섹션)
- MySQL 8.0 표준 지원 종료(2026-07-31) → 8.4로 결정 (설계의 "8.x" 범위 안이라 계약·설계 변경 없음)
- `validate` 경고: `global_secondary_index`의 `hash_key`가 provider 6.75.0에서 deprecated → GSI 안의 `key_schema { attribute_name, key_type = "HASH" }` 블록으로 바꿔 경고 해결

### Amazon MQ 대안 (결정: B)
| 안 | 내용 | 월 비용(상시) | 80h/월 | 장점 | 단점 |
|---|---|---|---|---|---|
| A. `mq.m7g.medium` RabbitMQ | 관리형 그대로, 타입만 올림 | ~$123 | ~$13.5 | 설계·계약·ESO 흐름 그대로 | 계획($25)의 약 5배. 데이터 계층 비용이 $80 → $180 |
| **B. 클러스터 안 RabbitMQ (채택, ADR-014)** | orders 차트의 `rabbitmq.create: true` (upstream 지원, `rabbitmq:3-management` 이미지) | ~$0 (노드 자원) | ~$0 | 비용 없음 | 관리형 아님, 5672 평문, Spot 회수 시 메시지 유실 가능 |
| C. `messaging.provider: in-memory` | 메시지 브로커 없이 실행 (차트 기본값) | $0 | $0 | 가장 단순 | 주문 이벤트 흐름이 사라져 포트폴리오 가치가 떨어짐 |
| D. ActiveMQ `mq.t3.micro` | 유일하게 남은 t3.micro | ~$25 | ~$2.7 | 싸다 | orders 앱이 지원하지 않음 → 불가 |

처음 추천은 A였다 ("작업할 때만 띄운다" 규칙이면 80h 기준 +$11). 사용자는 비용 0과 검증 대상(클러스터·배포 무중단)을 기준으로 B를 골랐다.

## 💰 리소스 상태와 비용 (MQ 제거 후)
- 이번 작업에서 만든 리소스 없음 (apply 안 함)
- 서울 On-Demand 단가 (2026-12-23 Pricing API): RDS `db.t4g.micro` $0.025/h (Multi-AZ $0.051/h), RDS gp3 $0.131/GB-월, Valkey `cache.t4g.micro` $0.0192/h, Secrets Manager $0.40/시크릿-월

| 항목 | 시간당 | 상시(730h) | 하루 8h × 30일(240h) | 8h × 10일(80h, 가드레일 기준) | 가드레일 §3 |
|---|---|---|---|---|---|
| RDS × 2 (인스턴스) | $0.050 | $36.5 | $12.0 | $4.0 | |
| RDS gp3 20GiB × 2 | — | $5.2 | $1.7 | $0.6 | |
| **RDS 소계** | | **$41.7** | **$13.7** | **$4.6** | ~$40 ✅ |
| ElastiCache Valkey × 1 | $0.0192 | $14.0 | $4.6 | $1.5 | ~$15 ✅ |
| Secrets Manager × 2 | — | $0.8 | $0.3 | $0.1 | 기타에 포함 |
| DynamoDB On-Demand | — | ~$0 | ~$0 | ~$0 | — |
| RabbitMQ (클러스터 안, 30-data 밖) | — | $0 | $0 | $0 | $0 ✅ (ADR-014) |
| **30-data 합계** | **~$0.07** | **~$57** | **~$19** | **~$6** | |

- 가드레일과 비교: RDS·Valkey는 일치. MQ가 빠져 원래 계획(~$25)보다도 싸다. 전체 합계는 상시 ~$260 → 약 $235, 80h 기준 ~$30 → 약 $27 수준 (main의 갱신된 `docs/03-cost-guardrails.md`가 기준)
- 참고: 제거 전 Amazon MQ `mq.m7g.medium`이었다면 $0.1682/h, 상시 $122.8, 80h $13.5였다
- `var.multi_az = true`면 RDS $0.102/h(스토리지도 2배), Valkey 2노드 $0.0384/h → 상시 약 $114 (데이터 계층만). 실습에서는 켜지 않는다
- RDS 백업(보존 1일, DB 크기 이하 무료)은 거의 0

## ⏭ 다음 할 일
- [x] 메인/사용자: Amazon MQ 대안 결정 → B (ADR-014, main `20b18dd`)
- [ ] Wave 2 apply 후: 실제 마이너 버전 기록(`engine_version_actual`), catalog(Go)↔MySQL 8.4 `caching_sha2_password`, orders(JDBC)↔PostgreSQL `force_ssl` 연결 확인
- [ ] Wave 2 apply 후: MySQL 8.4 기본 인증 `caching_sha2_password`로 catalog(Go, TLS 없는 DSN)가 연결되는지 catalog 로그에서 `Access denied`/`caching_sha2` 확인 (`kubectl logs -n catalog deploy/catalog | grep -iE 'access denied|caching_sha2'`)
- [ ] platform-gitops: orders 차트 `rabbitmq.create: true`와 RabbitMQ 계정 처리 (30-data에는 MQ 시크릿이 없다)
- [ ] infra-core와 확인: `node_security_group_id`가 실제 노드 ENI에 붙는 SG인지 (EKS 모듈의 node SG vs cluster primary SG)
- [ ] ADR 후보: ephemeral/write-only 비밀번호로 state에 비밀번호 남기지 않기 (Terraform `>= 1.11` 필요)
