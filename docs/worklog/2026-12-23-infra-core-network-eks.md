---
title: "2026-12-23-infra-core-network-eks"
type: worklog
phase: 1
author: infra-core
tags:
  - worklog
  - eks
  - terraform
  - vpc
date: 2026-12-23
---

# 2026-12-23 · Wave 1: 10-network, 20-eks 레이어 코드 작성 (infra-core)

## 🎯 목표
- `terraform/10-network`: VPC, 서브넷 9개 + 태그, NAT 1개, S3/DynamoDB Gateway 엔드포인트, 계약 outputs
- `terraform/20-eks`: EKS 1.36, Access Entries(2인 공용 SSO 역할), 애드온 6개, blue/green Graviton Spot 노드 그룹, Pod Identity 역할 4개, 계약 outputs
- apply는 하지 않는다. 10-network는 `terraform plan`까지, 20-eks는 10-network state가 없어 `validate`까지

## 🛠 한 일
| 작업 | 결과 |
|---|---|
| 모듈 최신 버전 확인 (Registry API) | ✅ vpc `6.9.0`, eks `21.31.0`, eks-pod-identity `2.12.0` |
| 10-network 구현 | ✅ `module.vpc` + `module.vpc_endpoints`, outputs 7개 |
| 10-network plan | ✅ `Plan: 33 to add, 0 to change, 0 to destroy` |
| SSO 관리자 역할 확인 (읽기 전용 `aws iam list-roles`) | ✅ `AWSReservedSSO_AdministratorAccess_<hash>` 1개, 경로 `/aws-reserved/sso.amazonaws.com/ap-northeast-2/` |
| 1.36 애드온 기본 버전 확인 (`describe-addon-versions`) | ✅ 6개 모두 arm64 지원 (아래 표) |
| 20-eks 구현 | ✅ `main.tf`(클러스터·애드온·노드 그룹·Access Entry), `pod_identity.tf`(역할 4개), outputs 7개 |
| tflint 설정 | ✅ `bootstrap/.tflint.hcl`을 두 레이어에 복사 (terraform recommended + aws ruleset 0.50.0) |

검증 결과:
```text
# 10-network, 20-eks 각각
$ terraform fmt -recursive                     # 변경 없음
$ terraform init -backend=false && terraform validate
Success! The configuration is valid.
$ tflint --init && tflint                      # 경고 없음 (exit 0)

# 10-network만 (AWS_PROFILE=awsproject, 메인 레포 backend.hcl, key=10-network/terraform.tfstate)
$ terraform plan
Plan: 33 to add, 0 to change, 0 to destroy.
```

### 10-network plan 요약
| 리소스 | 개수 | 비고 |
|---|---|---|
| VPC | 1 | 10.0.0.0/16 |
| 서브넷 | 9 | public 3(/24) · private 3(/20) · database 3(/24), AZ 2a/2b/2c |
| 라우트 테이블 | 3 | public, private(1개, NAT가 하나라서), database(기본 경로 없음) |
| 라우트 테이블 연결 | 9 | |
| 라우트 | 2 | public → IGW, private → NAT |
| IGW / NAT / EIP | 1 / 1 / 1 | NAT는 첫 public 서브넷(2a) |
| Gateway 엔드포인트 | 2 | s3, dynamodb → private 라우트 테이블 |
| DB 서브넷 그룹 | 1 | 이름 `retail` |
| 기본 SG / NACL / 라우트 테이블 관리 | 3 | 기본 SG 규칙을 비움 |
| **합계** | **33** | |

서브넷 태그는 public 3개에 `kubernetes.io/role/elb=1`, private 3개에 `kubernetes.io/role/internal-elb=1`이 붙는 것을 plan에서 확인했다.

### 1.36 애드온 기본 버전 (2026-12-23, 서울)
| 애드온 | 기본 버전 | 아키텍처 |
|---|---|---|
| vpc-cni | v1.23.3-eksbuild.2 | amd64, arm64 |
| coredns | v1.14.7-eksbuild.42 | amd64, arm64 |
| kube-proxy | v1.36.0-eksbuild.71 | amd64, arm64 |
| eks-pod-identity-agent | v1.4.1-eksbuild.3 | amd64, arm64 |
| aws-ebs-csi-driver | v1.70.0-eksbuild.1 | amd64, arm64 |
| metrics-server (커뮤니티 애드온) | v0.9.2-eksbuild.1 | amd64, arm64 |

### 고른 버전과 이유
| 대상 | 버전 | 이유 |
|---|---|---|
| `terraform-aws-modules/vpc/aws` | `6.9.0` | Registry 최신 안정 (2026-11-25). 요구 provider `aws >= 6.28` → 계약 `~> 6.0`(lock 6.75.0)과 호환. Gateway 엔드포인트는 같은 저장소의 `modules/vpc-endpoints` 하위 모듈을 같은 버전으로 |
| `terraform-aws-modules/eks/aws` | `21.31.0` | Registry 최신 (2026-12-22). 요구 provider `aws >= 6.59`, `time >= 0.9`, `tls >= 4.0` → lock 6.75.0으로 충족. v21은 v20과 입력 이름이 크게 다르다 (`cluster_name` → `name`, `cluster_version` → `kubernetes_version`, `cluster_addons` → `addons`) |
| `terraform-aws-modules/eks-pod-identity/aws` | `2.12.0` | Registry 최신 (2026-12-01). 요구 provider `aws >= 6.28`. LBC 공식 정책을 내장하고 있어 정책 JSON을 직접 관리하지 않아도 된다 |
| AWS provider | `~> 6.0` (lock 6.75.0) | 계약 §5. 20-eks lock에 `tls`, `time`, `cloudinit`, `null`이 새로 들어갔다 (eks 모듈이 쓰는 provider) |

> eks 21.31.0이 하루 전에 나온 버전이라 고민했다. 21.x 마이너는 기능 추가 위주이고, validate와 tflint가 통과해서 최신을 고정했다. apply에서 모듈 버그가 보이면 21.30.2로 내리는 것이 첫 번째 대안이다.

### 판단한 것
- **관리자 Access Entry를 SSO 역할에 명시적으로 준다**: 두 사람이 같은 Identity Center 권한 세트(`AdministratorAccess`)로 로그인하므로 계정에는 `AWSReservedSSO_AdministratorAccess_<hash>` 역할 하나만 있다. `enable_cluster_creator_admin_permissions = true`는 apply한 세션을 기준으로 권한을 주는데, 그 세션이 우연히 다른 주체면 상대방이 클러스터를 못 쓰게 된다. 그래서 이 옵션을 끄고, `data "aws_iam_roles"`(이름 정규식 + 경로 접두사)로 역할을 찾아 `AmazonEKSClusterAdminPolicy`(scope `cluster`)를 연결했다. 같은 역할로 apply하면서 옵션까지 켜 두면 같은 principal에 entry가 두 번 만들어져 충돌하므로 끄는 것이 맞다. 역할이 0개나 2개 이상이면 data source `postcondition`이 plan 단계에서 막는다.
- **Access Entry의 principal ARN에 경로를 그대로 둔다**: aws-containers, aws-iam 스킬에는 이 내용이 없어서 EKS 문서를 확인했다. "If the ARN is for an IAM role, it *can* include a path. ARNs in `aws-auth` `ConfigMap` entries, *can't* include a path." (creating-access-entries). 즉 경로를 지워야 한다는 것은 aws-auth 시절의 제약이다. `aws_iam_roles`가 주는 ARN(경로 포함)을 그대로 쓴다. → apply 뒤 `kubectl auth whoami`로 실제로 확인할 것.
- **endpoint**: public(허용 CIDR = `var.admin_cidrs`, 두 사람의 IP) + private. `0.0.0.0/0`은 variable validation으로 막았다.
- **컨트롤 플레인 로그 기본 끔**: 모듈 기본값이 `audit/api/authenticator` 3종 켜짐이라 명시적으로 `[]`로 덮어쓰고, 로그 그룹도 만들지 않게 했다 (`var.cluster_log_types`로 켤 수 있고 보존 3일).
- **KMS 키를 만들지 않음**: 모듈 기본값은 고객 관리형 KMS 키를 만들어 Secret을 암호화한다 (월 $1, 지우면 7~30일 삭제 대기). EKS 문서에 "Amazon EKS provides default envelope encryption for all Kubernetes API data in EKS clusters running Kubernetes version 1.28 or higher"이고 기본 키는 AWS 소유 키라고 되어 있다. 매일 만들고 지우는 학습 클러스터에서는 고객 관리형 키의 이점(키 정책 통제, CloudTrail 감사)보다 비용과 잔여 키 관리 부담이 크다고 판단. → **ADR 후보**
- **애드온 버전 = EKS 기본 버전 (`most_recent = false`)**: 설계 §5 "클러스터 버전에 맞는 기본값". 모듈 기본값은 `most_recent = true`라 apply할 때마다 버전이 달라질 수 있다. Phase 2 업그레이드 때 기본 버전이 바뀌는 것을 직접 보는 것도 학습 포인트.
- **애드온 생성 순서**: `vpc-cni`, `eks-pod-identity-agent`는 `before_compute = true`로 노드 그룹보다 먼저 만든다. CNI가 없으면 노드가 NotReady에 머물고, Pod Identity agent가 늦으면 먼저 뜬 파드가 자격 증명을 못 받는다. coredns, ebs-csi, metrics-server는 노드가 있어야 Ready가 되므로 노드 그룹 뒤에 만든다 (모듈 기본).
- **EBS CSI 연결은 애드온이 만든다**: `aws-ebs-csi-driver` 애드온의 `pod_identity_association`으로 연결하면 애드온이 설치되는 순간부터 컨트롤러가 자격 증명을 받는다. 별도 `aws_eks_pod_identity_association`으로 만들면 애드온 파드가 먼저 떠서 재시작이 필요할 수 있다. 이 역할만 `module.pod_identity_ebs_csi`로 따로 뺀 이유는, 애드온(→ 역할 ARN)과 다른 연결들(→ 클러스터 이름)이 한 for_each 모듈에 묶이면 의존 관계가 꼬이기 쉬워서다.
- **Pod Identity 역할 이름 고정**: 계약의 `retail-carts`, `retail-lbc`, `retail-eso`, `retail-ebs-csi`를 그대로 쓰려고 `use_name_prefix = false`. `retail-carts`는 정책 없이 만들고 이름을 `carts_role_name`으로 내보낸다 (30-data가 DynamoDB 정책을 붙임).
- **ESO 최소 권한**: 모듈의 `attach_external_secrets_policy`는 `ListSecrets`, `BatchGetSecretValue`(Resource `*`), `GetResourcePolicy`, `ListSecretVersionIds` 등도 넣는다 (모듈 `external_secrets.tf`에서 확인). 설계 §8대로 `GetSecretValue`, `DescribeSecret`만 `arn:...:secret:retail/*`에 허용하는 custom 정책을 붙였다. 계정 ID는 `aws_caller_identity`에서 가져온다 (하드코딩 없음).
- **EBS CSI 정책**: 모듈 내장 정책 대신 설계대로 AWS 관리형 `AmazonEBSCSIDriverPolicy`를 붙였다. AWS가 새 API에 맞춰 갱신해 준다.
- **노드 그룹**: `for name, ng in var.node_groups` → 키가 곧 노드 그룹 이름 (`use_name_prefix = false`, 계약). `kubernetes_version`은 키별로 지정 가능해서 green만 새 버전으로 올리는 blue/green이 된다. AL2023 arm64, Spot, 루트 디스크 gp3 20GiB 암호화, 라벨 `node-group=<키>`.
- **노드 IMDS**: 모듈 기본값이 IMDSv2 필수 + hop limit 1이라 파드에서는 IMDS에 닿지 않는다. Pod Identity를 쓰니 자격 증명에는 문제가 없지만, IMDS로 리전/VPC를 알아내는 컨트롤러(LBC)는 `region`, `vpcId`를 values로 명시해야 한다 (계약 annotation `aws_region`, `aws_vpc_id`가 이 용도).
- **AZ**: 하드코딩하지 않고 `aws_availability_zones`에서 정렬 후 앞 3개(2a/2b/2c). 서울에는 2d도 있지만 설계가 3 AZ.

### bootstrap local state 분실 대비
에이전트 정의에 있던 검토 항목이지만, 이미 메인이 **ADR-013(bootstrap state를 S3 버킷으로 마이그레이션)** 으로 결정하고 반영했다 (`f918160`). 이번 작업에서는 다시 다루지 않았다.

### 리뷰 반영 (reviewer, 차단 없음)
| 항목 | 반영 |
|---|---|
| [권장] 연장 지원 자동 전환 | `upgrade_policy = { support_type = "STANDARD" }` 추가 (모듈 v21 입력 `upgrade_policy`). 지정하지 않으면 AWS 기본값 EXTENDED가 적용돼 표준 지원이 끝나면 요금이 6배로 자동 전환된다. STANDARD면 표준 지원 종료 시 자동 업그레이드된다 |
| [참고] IRSA | `enable_irsa = false`. Pod Identity만 쓰므로 OIDC 공급자가 필요 없다. 설계 §15 "carts가 Pod Identity를 지원하지 않으면 IRSA로 대체"를 택할 때만 켠다 |
| [참고] admin_cidrs | validation에 "모든 항목이 /24 이상으로 좁을 것" 추가, `0.0.0.0/0` 금지 유지 |
| [참고] MQ 흔적 | 10-network 주석에서 MQ 언급 제거 (ADR-014) |
| [참고] eks 21.31.0 | CHANGELOG 확인: 21.30.2 → 21.31.0 변경은 Karpenter 컨트롤러 IAM 권한(노드 재부팅) 하나뿐이라 이 구성에 영향 없음 → 유지 |
| 노드 IMDS와 carts | hop limit 1이라 carts 파드도 IMDS로 리전을 못 알아낸다. hop limit은 바꾸지 않고, platform-gitops가 carts ConfigMap으로 `AWS_REGION`을 주입한다 (리뷰 B1) |
| 레이어 교체 주의 | 20-eks를 교체(replace)해 `retail-carts` 역할이 다시 만들어지면 30-data를 다시 apply해야 carts의 DynamoDB 정책이 붙는다 |
| 로컬 정리 | `10-network/.terraform` 삭제 후 `init -backend=false && validate` 통과 확인 |

## 📚 배운 것
- **Gateway vs Interface 엔드포인트**: Gateway(S3, DynamoDB)는 라우트 테이블에 prefix list 경로를 넣는 방식이라 무료. Interface(ECR API, STS 등)는 서브넷마다 ENI를 만들어 시간당 요금이 붙는다. 그래서 Gateway만 썼다.
- **private ECR 이미지와 S3 엔드포인트**: ECR은 이미지 레이어를 S3에서 내려준다. 그래서 S3 Gateway 엔드포인트만 있어도 레이어 다운로드는 NAT를 타지 않는다 (ECR API 호출과 public ECR은 여전히 NAT).
- **Access Entries와 aws-auth의 차이**: aws-auth ConfigMap은 클러스터 안의 객체라 잘못 고치면 관리자도 잠긴다. Access Entry는 EKS API 리소스라 IAM 권한만 있으면 밖에서 고칠 수 있고, 역할 ARN에 경로를 넣을 수 있다.
- **Access Policy와 scope**: `AmazonEKSClusterAdminPolicy` + `type = cluster`는 모든 네임스페이스에 cluster-admin. `type = namespace`로 좁힐 수도 있다.
- **IAM Identity Center 역할**: 권한 세트를 계정에 할당하면 `AWSReservedSSO_<권한세트>_<hash>` 역할이 `/aws-reserved/sso.amazonaws.com/<region>/` 경로에 생긴다. 사용자는 이 역할을 assume한 세션(`assumed-role/...`)으로 들어온다.
- **VPC CNI prefix delegation**: ENI 슬롯마다 IP 1개 대신 /28 prefix(16개)를 붙인다. 파드 수 한도가 크게 늘지만 IP를 16개 단위로 잡으므로 서브넷이 넉넉해야 한다 (/20 = 4096개).
- **EKS 애드온 `before_compute`**: Terraform 모듈이 애드온을 노드 그룹 전/후 두 묶음으로 나눠 만드는 이유 (CNI가 먼저 있어야 노드가 Ready).
- **Pod Identity vs IRSA**: IRSA는 클러스터별 OIDC 공급자 + SA 어노테이션 + 신뢰 정책에 클러스터 OIDC URL이 박힌다. Pod Identity는 신뢰 주체가 `pods.eks.amazonaws.com` 하나라 역할을 여러 클러스터에서 재사용할 수 있고, 연결은 EKS API로 만든다.
- **EKS 기본 envelope 암호화**: 1.28+는 모든 Kubernetes API 데이터를 AWS 소유 KMS 키로 envelope 암호화한다. 고객 관리형 키는 선택.
- **모듈 기본값을 의심하기**: eks 모듈은 로그 3종, KMS 키, `most_recent = true`가 기본이다. 기본값이 곧 비용과 재현성에 영향을 준다.

## 🚨 문제와 해결
- 큰 문제 없음. 트러블슈팅 draft는 만들지 않았다.
- 참고: worktree 격리 환경에서 `cd ... && 여러 명령`을 한 줄로 묶은 Bash는 안전 검사에 걸려 거부됐다. 명령을 나누고 파일은 Write 도구로 쓰는 방식으로 진행했다 (프로젝트 문제는 아님).

## 💰 리소스 상태와 비용
- 만든 리소스 없음 (plan만). plan 파일은 저장하지 않았다.
- Wave 2에서 10 + 20을 올렸을 때 예상 시간당 비용 (서울, 2026-12-23 조회):

| 항목 | 단가 | 시간당 |
|---|---|---|
| EKS 컨트롤 플레인 (표준 지원) | $0.10/h | $0.100 |
| NAT Gateway | $0.059/h + $0.059/GB (Pricing API) | $0.059 + 데이터 |
| NAT용 퍼블릭 IPv4 (EIP) | $0.005/h | $0.005 |
| Spot 노드 3대 (t4g/m6g/m7g.medium) | 대략 $0.009~0.030/h (spot price history) | 약 $0.06 |
| EBS gp3 20GiB × 3 | 약 $0.0912/GB-월 | 약 $0.008 |
| **합계** | | **약 $0.23/h (데이터 별도)** |

## ⏭ 다음 할 일
- [ ] (사용자) `terraform/20-eks/terraform.tfvars` 작성: `cluster_version = "1.36"`, `admin_cidrs`에 두 사람 IP/32
- [ ] (사용자) `make 10-network` → `make 20-eks`
- [ ] apply 뒤 확인: `aws eks update-kubeconfig --name retail-eks`, `kubectl auth whoami`(SSO 역할로 인식되는지), `kubectl get nodes -L node-group,eks.amazonaws.com/capacityType`, `aws eks list-addons`, `aws eks list-pod-identity-associations`
- [ ] 노드의 파드 한도 확인: `kubectl get node -o jsonpath='{.items[*].status.allocatable.pods}'` (prefix delegation이 max-pods 계산에 반영됐는지. 문서에는 MNG가 자동 계산한다는 문장이 없어서 직접 확인)
- [ ] NAT `BytesOutToDestination`으로 Gateway 엔드포인트 효과 확인 (설계 §4)
