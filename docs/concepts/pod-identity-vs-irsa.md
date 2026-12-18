---
title: "pod-identity-vs-irsa"
type: concept
phase: 1
tags:
  - concept
  - eks
  - iam
updated: 2026-12-19
---

# EKS Pod Identity와 IRSA

> 한 줄: **둘 다 "이 쿠버네티스 ServiceAccount로 도는 파드에게 이 IAM 역할의 임시 자격 증명을 준다"는 방법이다. 차이는 신뢰를 어떻게 맺느냐다.**
> 관련: [ADR-006](../02-decision-log.md#adr-006) · [01-phase1-architecture](../01-phase1-architecture.md) §8 · 기초는 [phase1-concepts](phase1-concepts.md) §4

## 왜 필요한가
- carts 파드는 DynamoDB를, LBC는 ELB API를, ESO는 Secrets Manager를 불러야 한다. AWS API를 부르려면 자격 증명이 필요하다.
- 나쁜 방법: 액세스 키를 Secret에 넣기(장기 키 유출 위험), 노드 IAM 역할에 다 붙이기(그 노드의 모든 파드가 같은 권한을 가짐).
- 좋은 방법: **파드(ServiceAccount) 단위로** 역할을 연결하고 임시 자격 증명을 받기 → IRSA 또는 Pod Identity.

## 핵심
| | IRSA (IAM Roles for Service Accounts) | EKS Pod Identity |
|---|---|---|
| 신뢰 방식 | 클러스터의 **OIDC 발급자**를 IAM에 등록하고, 역할 신뢰 정책에 그 발급자 URL과 `system:serviceaccount:<ns>:<sa>`를 적는다 | 역할 신뢰 정책은 서비스 주체 `pods.eks.amazonaws.com` 하나만 믿는다 |
| 연결 방법 | ServiceAccount에 annotation `eks.amazonaws.com/role-arn` | EKS API로 **association**(클러스터 + ns + sa ↔ 역할) 생성 |
| 노드 쪽 준비 | 없음 (웹훅이 환경 변수와 토큰을 주입) | `eks-pod-identity-agent` 애드온(데몬셋)이 자격 증명을 건넴 |
| 재구축하면 | 새 클러스터 = 새 OIDC URL → 공급자 등록과 **신뢰 정책을 다시** 만들어야 함 | 역할은 그대로, association만 다시 만들면 됨 |
| SDK 요구 | 웹 ID 토큰 자격 증명 지원 (오래전부터 지원) | 컨테이너 자격 증명 공급자 지원 (비교적 최신 SDK 버전 필요) |

## 이 프로젝트에서 어디에 썼나
| ns/sa | 역할 | 권한 |
|---|---|---|
| `carts/carts` | `retail-carts` | DynamoDB `retail-carts` 테이블과 인덱스 CRUD |
| `kube-system/aws-load-balancer-controller` | `retail-lbc` | LBC 공식 정책 |
| `external-secrets/external-secrets` | `retail-eso` | Secrets Manager `retail/*` 읽기 |
| `kube-system/ebs-csi-controller-sa` | `retail-ebs-csi` | `AmazonEBSCSIDriverPolicy` |
- 20-eks가 역할과 association을 만들고, carts의 DynamoDB 정책은 30-data가 `carts_role_name`에 붙인다 ([계약](../04-interface-contract.md) §2)
- 고른 이유: 자주 지우고 다시 만드는 환경이라 재구축이 쉬운 쪽

## 흔한 오해
- **"Pod Identity로 바꾸면 차트도 고쳐야 한다"** → carts 차트에는 IRSA annotation 설정이 있지만, Pod Identity는 annotation 없이 association만 있으면 된다. annotation은 비워 둔다.
- **"Pod Identity는 모든 앱에서 그냥 된다"** → 앱 안의 AWS SDK가 컨테이너 자격 증명 공급자를 지원해야 한다. carts(Java AWS SDK v2)가 지원하는지 **확인 필요**. 안 되면 IRSA로 대체 ([설계 §15](../01-phase1-architecture.md)).
- **"파드 IAM이 있으니 네트워크도 파드 단위로 막힌다"** → IAM은 AWS API 권한일 뿐이다. DB 포트 접근은 보안 그룹이 정하고, 이 프로젝트는 노드 SG 단위라 같은 노드의 다른 파드도 DB 포트에 닿을 수 있다.

## 스스로 설명해 보기
- `make down && make up` 후 IRSA였다면 어떤 리소스를 다시 만들어야 하나? Pod Identity는?
- 구축 후 확인 명령: `aws eks list-pod-identity-associations --cluster-name retail-eks`
