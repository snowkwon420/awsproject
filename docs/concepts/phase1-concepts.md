---
title: "phase1-concepts"
type: concept
phase: 1
tags:
  - concept
  - eks
  - aws
updated: 2026-12-18
---

# Phase 1 설계를 이해하기 위한 개념

> 설계 문서 [01-phase1-architecture](../01-phase1-architecture.md)에 나오는 개념을 설계 순서대로 정리했다. 직접 써 보면서 이해가 바뀌면 이 문서를 고친다.

## 0. 큰 그림: 요청 하나가 흘러가는 길
```
사용자 → ALB(public subnet) → ui 파드 → checkout 파드 → orders 파드
       → orders가 RDS PostgreSQL에 주문 저장 + Amazon MQ에 "주문됨" 이벤트 전송
```
설계는 이 길을 **어디에(네트워크)**, **무엇으로(EKS와 데이터 서비스)**, **어떤 권한으로(IAM·보안)**, **어떻게 끊김 없이(무중단)**, **어떻게 관리할지(Terraform, GitOps)** 정한 것이다.

## 1. 쿠버네티스와 EKS
| 개념 | 한 줄 정의 | 이 프로젝트에서 |
|---|---|---|
| 컨테이너 | 앱과 실행 환경을 묶은 상자 | 서비스 5개가 각각 이미지 |
| 쿠버네티스 | 컨테이너를 배치하고, 죽으면 다시 띄우고, 개수를 유지하는 관리자 | |
| EKS | AWS가 쿠버네티스 컨트롤 플레인(두뇌)을 대신 운영 | 시간당 $0.10 |
| 노드 | 컨테이너가 실제로 도는 EC2 | Graviton Spot 3대 |
| 파드 | 쿠버네티스의 최소 실행 단위 | |
| Deployment | "이 파드를 N개 유지해"라는 선언 | replicas 2 |
| Service | 파드 앞의 고정 주소 | `http://catalog.catalog.svc` |
| Namespace | 클러스터 안의 폴더 | 서비스마다 하나 |
| Helm 차트 | 쿠버네티스 설정 묶음을 values로 찍어내는 템플릿 | upstream 차트 + 우리 values |

핵심: 원하는 상태를 선언하면 쿠버네티스가 그 상태를 계속 유지한다. 이것이 무중단의 기반이다.

## 2. 네트워크
- **VPC**: AWS 안의 나만의 사설 네트워크 (10.0.0.0/16)
- **서브넷 3종류**: public(로비: ALB, NAT), private(사무실: 노드와 파드), database(금고: RDS 등)
- **AZ**: 리전 안의 물리적으로 떨어진 데이터센터. 3곳에 나누면 한 곳이 멈춰도 계속 동작
- **NAT Gateway**: private 서버가 밖으로만 나갈 수 있는 문. 월 약 $45라서 1개만 둔다
- **VPC 엔드포인트**: AWS 서비스로 NAT 없이 가는 내부 통로. Gateway 형(S3, DynamoDB)은 무료, Interface 형은 유료
- **VPC CNI**: EKS에서는 파드마다 VPC 실제 IP가 붙는다 → private 서브넷을 /20으로 크게 잡음
- **Prefix Delegation**: IP를 16개 묶음으로 받아 작은 인스턴스의 파드 수 제한을 늘림

## 3. EKS 클러스터
- **버전 지원 기간**: 표준 약 14개월($0.10/h) → 연장 12개월($0.60/h). **N-1로 시작**해 Phase 2에서 업그레이드를 연습한다
- **Managed Node Group**: AWS가 관리하는 노드 묶음. 교체할 때 파드를 안전하게 옮기는 작업을 도와준다
- **Blue/Green 노드 그룹**: 기존 그룹(blue)은 두고, 새 그룹(green)을 만들어 파드를 옮긴 뒤 blue를 삭제한다
- **Spot**: AWS의 남는 서버를 싸게 빌림. 2분 예고 후 회수될 수 있어 인스턴스 타입을 섞는다
- **Graviton**: AWS가 만든 ARM CPU. 같은 성능에 약 20% 저렴
- **애드온**: vpc-cni(파드 IP), coredns(클러스터 DNS), kube-proxy(Service → 파드 전달), pod-identity-agent(파드 AWS 권한), ebs-csi(디스크), metrics-server(사용량)
- **Access Entries**: 누가 `kubectl`로 접근할 수 있는지 EKS API로 관리 (예전 `aws-auth` ConfigMap 대체)

## 4. 권한과 보안
- **Pod Identity**: "이 네임스페이스의 이 서비스 계정 = 이 IAM 역할"로 연결하면 파드가 임시 자격 증명을 자동으로 받는다. IRSA보다 재구축이 쉽다
- **보안 그룹**: 리소스별 방화벽. "RDS는 노드에서 오는 3306만 허용"
- **Secrets Manager + ESO**: Terraform이 비밀번호 생성 → Secrets Manager(금고) → ESO가 K8s Secret으로 복사 → 파드가 읽음. Git에는 금고의 **주소만** 남는다

## 5. 트래픽 입구
- **ALB**: AWS HTTP 로드밸런서
- **Ingress**: "이 경로는 이 서비스로"라는 선언
- **AWS Load Balancer Controller**: Ingress를 보고 실제 ALB를 만든다
- **IngressGroup**: 여러 Ingress가 ALB 하나를 공유
- **target-type: ip**: ALB가 파드 IP로 바로 보냄
- ALB를 고른 이유: Phase 3 카나리에서 "새 버전 10% / 기존 90%"처럼 트래픽 비율을 나눌 수 있다

## 6. 무중단 장치
| 장치 | 역할 | 없으면 |
|---|---|---|
| replicas 2 | 같은 파드 2개 유지 | 옮기는 순간 중단 |
| PDB | 한 번에 최대 1개만 내려도 된다는 약속 | drain 때 동시에 다 내려갈 수 있음 |
| topologySpread | AZ나 노드에 분산 | 같은 노드에 몰려 함께 내려감 |
| readiness probe | 준비된 파드만 트래픽 받음 | 부팅 중인 파드로 요청이 가서 에러 |
| preStop + grace period | 종료 전 처리 중인 요청 마무리 | 처리 중인 요청이 끊김 |
| drain | 노드를 막고 파드를 안전하게 내보냄 | |

함정: PDB `minAvailable: 2`와 replicas 2를 함께 쓰면 drain이 영원히 멈춘다 → `maxUnavailable: 1`만 사용

## 7. 데이터 서비스
| 서비스 | 무엇 | 사용처 |
|---|---|---|
| RDS | 관리형 관계형 DB | catalog(MySQL), orders(PostgreSQL) |
| DynamoDB | 서버 없는 Key-Value DB, 사용량 과금 | carts |
| ElastiCache Valkey | 메모리 캐시 (Redis 오픈소스 후속, 더 저렴) | checkout |
| Amazon MQ RabbitMQ | 메시지 큐, 이벤트 비동기 전달 | orders |

Single-AZ를 고른 이유: 이 프로젝트가 검증하는 것은 클러스터와 배포의 무중단이지 DB 장애 조치가 아니다.

## 8. 관리 방식
### 도구별 역할
| 도구 | 역할 |
|---|---|
| AWS CLI | 로그인(자격 증명 설정)과 조회 |
| Terraform | AWS 리소스 생성, 변경, 삭제 |
| Git + ArgoCD | 클러스터 안의 것 생성, 변경 |
| kubectl, 콘솔 | 확인과 디버깅 |

- Terraform은 AWS CLI를 호출하지 않는다. 둘 다 AWS API를 부르고, `~/.aws`의 로그인 정보만 공유한다
- **원칙**: 바꾸는 일은 코드로만, CLI와 콘솔은 보기만. 손으로 바꾸면 코드와 실제가 어긋나는 **drift**가 생기고, 다음 apply나 ArgoCD 동기화 때 되돌아간다

### Terraform
- **state**: Terraform이 만든 것을 기억하는 장부. S3에 보관
- **lockfile**: 동시에 apply하지 못하게 거는 잠금 (S3만으로 가능)
- **레이어 분리**: 부분적으로 올리고 내릴 수 있고, 실수했을 때 영향 범위가 작다. 레이어 간 값은 `terraform_remote_state`로 전달

### GitOps
- **GitOps**: Git에 적힌 상태로 클러스터를 맞추는 방식
- **ArgoCD**: Git을 보고 클러스터를 동기화하는 도구
- **app-of-apps**: 루트 앱 하나가 나머지 앱을 불러오는 구조
- **sync-wave**: 설치 순서 (LBC, ESO가 앱보다 먼저)
- **경계**: Terraform은 AWS 리소스와 ArgoCD 설치까지, ArgoCD는 클러스터 안의 모든 것. 같은 것을 둘이 관리하면 서로 덮어쓴다

## 9. 배포 파이프라인 (Phase 3 미리 보기)
```
push → GHA 빌드 → ECR (OIDC 인증, 장기 키 없음) → gitops 이미지 태그 변경
     → ArgoCD 동기화 → Rollouts: 10% → 지표 확인 → 30% → 60% → 100%  (에러가 늘면 자동 롤백)
```
- **카나리**: 일부 트래픽만 새 버전으로 보내 위험 확인
- **Blue-Green**: 새 버전 전체를 옆에 띄우고 한 번에 전환
- **OIDC**: GitHub가 신원을 증명하면 AWS가 임시 권한을 준다
