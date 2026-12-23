---
title: "03-cost-guardrails"
type: project
status: active
tags:
  - personal-project
  - eks
  - cost
updated: 2026-12-18
---

# 비용 가드레일

> 원칙: **상시 유지하는 것은 bootstrap뿐이다.** 나머지는 작업할 때만 띄운다.

## 1. 운영 규칙
- 작업이 끝나면 `make down`을 실행한다. 다음 작업은 `make up`으로 시작한다
- AWS Budgets 알림: 관리 계정 콘솔에서 설정 — zero-spend(1센트라도 나오면), 월 $50(85%·100%·예상 초과). 조직 전체 합산이며 수신자는 2명 (ADR-012). 예산은 경고일 뿐 차단하지 않는다
- 작업 일지에 띄운 시간과 내린 시간을 남긴다
- EKS **연장 지원 버전은 사용 금지**. 컨트롤 플레인 요금이 시간당 $0.10에서 $0.60으로 오른다

## 2. 항목별 절감 결정
| 항목 | 선택 | 피한 것 |
|---|---|---|
| 노드 | Graviton Spot 3대 | On-Demand, Auto Mode |
| NAT | 1개 | AZ마다 1개 |
| VPC 엔드포인트 | S3, DynamoDB Gateway(무료) | Interface 엔드포인트 |
| RDS ×2 | db.t4g.micro Single-AZ | Aurora (최소 사양이 medium) |
| 캐시 | ElastiCache Valkey t4g.micro 1대 | Redis OSS, 복제본 |
| MQ | 클러스터 안 RabbitMQ (추가 비용 $0, ADR-014) | Amazon MQ mq.m7g.medium (서울 최소, 상시 월 ~$123) |
| 검색 | 사용 안 함 | OpenSearch |
| LB | ALB 1개 공유 | 서비스마다 LB |
| 모니터링 | 클러스터 안 Prometheus | Container Insights, AMP |
| 로그 | 컨트롤 플레인 로그 끔, 보존 3일 | 기본값(무기한 보존) |
| ECR | 이미지 10개만 유지하는 lifecycle 정책 | 무제한 보관 |
| CI | public 레포 GitHub Actions(무료) | CodeBuild |

## 3. 예상 비용 (서울 리전, 대략적인 수치. 구축 후 Cost Explorer로 확인)
| 항목 | 시간당 | 상시 운영 시 월 비용 |
|---|---|---|
| EKS 컨트롤 플레인 | $0.10 | ~$73 |
| NAT Gateway | ~$0.06 + 데이터 | ~$45 |
| Spot 노드 3대 | ~$0.05 | ~$35 |
| ALB (+ 3개 AZ public IPv4 약 $0.015/h 포함) | ~$0.045 | ~$32 |
| RDS ×2 | ~$0.05 | ~$40 |
| ElastiCache | ~$0.02 | ~$15 |
| RabbitMQ (클러스터 안) | $0 | $0 |
| 기타 (EBS, Secrets Manager, CloudWatch) | — | ~$10 |
| **합계** | **약 $0.35** | **약 $260** |

- 하루 8시간 × 월 10일(80시간): **약 $30**
- 모두 내린 상태: **$1 미만** (S3 state, ECR 저장 용량)

## 4. 내릴 때 체크리스트 (고아 리소스 방지)
- [ ] `make down`(= `down-k8s` → `down-infra`)을 쓴다. `down-k8s`가 ArgoCD 앱을 순서대로 지우고 ALB·LBC 보안 그룹·PV가 남았는지 검사한 뒤 실패하면 멈춘다
- [ ] 40 → 30 → 20 → 10 순서로 destroy
- [ ] EC2 콘솔에서 남은 ENI, EBS 볼륨, 로드밸런서가 없는지 확인
- [ ] CloudWatch 로그 그룹 `/aws/eks/*` 정리
