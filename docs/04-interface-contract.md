---
title: "04-interface-contract"
type: project
status: active
tags:
  - personal-project
  - eks
  - terraform
updated: 2026-12-24
---

# 레이어 인터페이스 계약

> 목적: Terraform 레이어와 gitops가 서로 주고받는 **값의 이름과 형식**을 먼저 고정한다. 그래야 에이전트들이 서로를 기다리지 않고 동시에 코드를 쓸 수 있다.
> 관련: [01-phase1-architecture](01-phase1-architecture.md) · [02-decision-log](02-decision-log.md) (ADR-010, ADR-011) · [05-agent-workflow](05-agent-workflow.md)

**규칙**: 이 문서에 있는 이름은 마음대로 바꾸지 않는다. 바꿔야 하면 메인 세션에 요청하고, 이 문서와 사용하는 쪽 코드를 함께 고친다.

## 1. 값이 흐르는 방향

```mermaid
flowchart LR
  net[10-network] -->|vpc, subnets| eks[20-eks]
  net -->|vpc, db subnets| data[30-data]
  eks -->|node SG, carts·orders 역할 이름| data
  eks -->|cluster 접속 정보| plat[40-platform]
  net -->|vpc_id| plat
  data -->|엔드포인트| plat
  plat -->|ArgoCD cluster secret<br/>annotations| gitops[gitops ApplicationSet]
```

- 레이어 사이: `terraform_remote_state` (S3 `awsproject-tfstate-<account_id>/<layer>/terraform.tfstate`)
- Terraform → gitops: **ArgoCD cluster secret의 annotation** (GitOps Bridge 패턴, ADR-011). 재구축할 때마다 바뀌는 값(VPC ID, DB 엔드포인트 등)을 Git에 고정하지 않기 위해서다

## 2. 레이어별 outputs

### 10-network
| output | 타입 | 예시 | 쓰는 곳 |
|---|---|---|---|
| `vpc_id` | string | `vpc-0abc...` | 20-eks, 30-data, 40-platform |
| `vpc_cidr_block` | string | `10.0.0.0/16` | 30-data (필요하면) |
| `azs` | list(string) | `["ap-northeast-2a", ...]` | 참고용 |
| `public_subnet_ids` | list(string) | 3개 | 참고용 (ALB는 태그로 찾음) |
| `private_subnet_ids` | list(string) | 3개 | 20-eks |
| `database_subnet_ids` | list(string) | 3개 | 30-data (ElastiCache) |
| `database_subnet_group_name` | string | `retail` | 30-data (RDS) |

### 20-eks
| output | 타입 | 쓰는 곳 |
|---|---|---|
| `cluster_name` | string (`retail-eks`) | 40-platform |
| `cluster_endpoint` | string | 40-platform (helm/kubernetes provider) |
| `cluster_certificate_authority_data` | string (base64) | 40-platform |
| `cluster_version` | string | 참고용, Phase 2 |
| `node_security_group_id` | string | 30-data (데이터 SG 인바운드 출발지) |
| `carts_role_name` | string (`retail-carts`) | 30-data (DynamoDB 정책 연결) |
| `orders_role_name` | string (`retail-orders`) | 30-data (SQS 정책 연결, ADR-015) |
| `pod_identity_role_arns` | map(string): `carts`, `orders`, `lbc`, `eso`, `ebs_csi` | 참고용 |

### 30-data
| output | 타입 | 형식 | 쓰는 곳 |
|---|---|---|---|
| `catalog_db_endpoint` | string | `host:3306` | 40-platform |
| `orders_db_endpoint` | string | `host:5432` | 40-platform |
| `carts_table_name` | string | `retail-carts` | 40-platform |
| `checkout_redis_endpoint` | string | `host:6379` | 40-platform |
| `orders_queue_name` | string | `retail-orders-events` | 40-platform (ADR-015) |
| `secret_names` | map(string): `catalog_db`, `orders_db` | `retail/catalog-db` 등 | 참고용 |

> 엔드포인트는 차트 values에 그대로 넣을 수 있는 형식(포트 포함)으로 내보낸다.
> orders 메시징은 **Amazon SQS Standard** (ADR-015, ADR-014 대체). 30-data가 큐와 orders 역할의 SQS 정책을 만든다.

### 40-platform
| output | 내용 |
|---|---|
| `argocd_access` | ArgoCD UI 접속 방법 안내 문자열 (port-forward 명령, 초기 비밀번호 조회 명령) |

`40-platform/remote_state.tf`에는 `network`, `eks`, `data` 세 개를 읽도록 추가한다 (현재는 eks만 있음).

## 3. 이름 규칙

접두사는 `var.project` (`retail`).

### AWS 리소스
| 종류 | 이름 | 레이어 |
|---|---|---|
| EKS 클러스터 | `retail-eks` | 20 |
| 노드 그룹 | `var.node_groups`의 키 (`blue`, `green`) | 20 |
| IAM 역할 (Pod Identity) | `retail-carts`, `retail-orders`, `retail-lbc`, `retail-eso`, `retail-ebs-csi` | 20 |
| 보안 그룹 | `retail-mysql`, `retail-postgres`, `retail-valkey` | 30 |
| RDS 식별자 / DB 이름 | `retail-catalog` / `catalog`, `retail-orders` / `orders` | 30 |
| DynamoDB | `retail-carts` (PK `id`, GSI `idx_global_customerId`) | 30 |
| SQS | `retail-orders-events` (Standard, SSE-SQS) | 30 |
| ElastiCache | `retail-checkout` | 30 |
| Secrets Manager | `retail/catalog-db`, `retail/orders-db` | 30 |
| ECR | `retail-store-sample-{ui,catalog,cart,orders,checkout}` (upstream 이미지 이름을 따라 `cart` 단수. 서비스·네임스페이스는 `carts`) | bootstrap |
| GitHub Actions OIDC 역할 | `retail-github-actions` (main 브랜치만, ECR push 권한만) | bootstrap |

Secrets Manager 값은 JSON `{"username": "...", "password": "..."}` 형식으로 저장한다.

### Kubernetes
| 종류 | 이름 |
|---|---|
| 앱 네임스페이스 / ServiceAccount | 서비스 이름과 같게: `ui`, `catalog`, `carts`, `orders`, `checkout` |
| 플랫폼 네임스페이스 | `argocd`, `external-secrets`, `argo-rollouts`, `monitoring`, LBC는 `kube-system` |
| Pod Identity 연결 (ns/sa) | `carts/carts`, `orders/orders`, `kube-system/aws-load-balancer-controller`, `external-secrets/external-secrets`, `kube-system/ebs-csi-controller-sa` |
| ESO 저장소 | `ClusterSecretStore` `aws-secrets-manager` |
| ESO가 만드는 Secret | `catalog/catalog-db`, `orders/orders-db`  |
| ALB IngressGroup | `retail` |

## 4. ArgoCD cluster secret (GitOps Bridge)

40-platform이 `argocd` 네임스페이스에 in-cluster용 cluster secret을 만들고, 아래 annotation에 값을 담는다. gitops의 ApplicationSet은 **cluster generator**로 이 값을 읽어 Helm values에 넣는다. ApplicationSet은 `goTemplate: true`와 `goTemplateOptions: ["missingkey=error"]`로 통일하고, 값은 `{{ .metadata.annotations.<key> }}`로 참조한다 (키가 빠졌을 때 빈 값으로 배포되지 않고 에러가 나게 하려는 것).

| annotation | 값 출처 |
|---|---|
| `aws_region` | var.region |
| `aws_account_id` | caller identity |
| `aws_cluster_name` | 20-eks `cluster_name` |
| `aws_vpc_id` | 10-network `vpc_id` (LBC `vpcId`) |
| `catalog_db_endpoint` | 30-data |
| `orders_db_endpoint` | 30-data |
| `carts_table_name` | 30-data |
| `orders_queue_name` | 30-data (ADR-015) |
| `checkout_redis_endpoint` | 30-data |
| `ui_inbound_cidrs` | 40-platform `var.ui_inbound_cidrs` (쉼표로 이은 CIDR). **비어 있으면 annotation을 만들지 않는다** → ui ALB는 출발지 제한 없음. 실제 IP는 Git에 넣지 않는다 |

| label | 값 | 용도 |
|---|---|---|
| `environment` | `dev` | ApplicationSet selector |

annotation 키를 추가하면 이 표에 먼저 적는다.

## 5. 버전 고정
| 대상 | 값 |
|---|---|
| Terraform | `>= 1.10` |
| AWS provider | `~> 6.0` (모든 레이어 같게) |
| 커뮤니티 모듈, Helm 차트 | 구현할 때 최신 안정 버전을 **정확한 버전으로 고정**하고, 작업 일지에 선택 이유와 함께 기록한다 |
| 서비스 차트 (`gitops/charts`) | upstream 1.6.3 fork. **이 레포의 git 커밋으로 고정**된다 (ADR-016) |
