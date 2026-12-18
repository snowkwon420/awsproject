# awsproject — EKS Retail Store

EKS 기반 AWS 인프라 구축과 운영 프로젝트. 샘플 앱은 [retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app)을 사용한다.

## 목표
1. 구축해서 띄우기
2. 무중단 클러스터 패치
3. 무중단 배포 파이프라인

## 문서
| 문서 | 내용 |
|---|---|
| [00-roadmap](docs/00-roadmap.md) | 단계별 계획과 완료 기준 |
| [01-phase1-architecture](docs/01-phase1-architecture.md) | Phase 1 상세 설계 |
| [02-decision-log](docs/02-decision-log.md) | ADR |
| [03-cost-guardrails](docs/03-cost-guardrails.md) | 비용 절감 규칙, 예상 비용 |
| [04-interface-contract](docs/04-interface-contract.md) | 레이어 사이 값 계약 |
| [05-agent-workflow](docs/05-agent-workflow.md) | 에이전트 협업 규칙 |

## 구조
```
terraform/
  bootstrap/    상시 유지: tfstate S3, ECR, GitHub OIDC, Budgets (local state)
  10-network/   VPC, 서브넷, NAT, Gateway 엔드포인트
  20-eks/       EKS, 노드 그룹(blue/green), 애드온, Pod Identity
  30-data/      RDS x2, DynamoDB, ElastiCache Valkey, Amazon MQ, Secrets Manager
  40-platform/  ArgoCD + 루트 Application + cluster secret (GitOps Bridge)
gitops/         ArgoCD가 관리하는 플랫폼 컴포넌트와 앱
loadtest/       k6 (Phase 2~3 무중단 검증)
```

## 사용법
```bash
make backend      # backend.hcl 생성 (account id 자동 입력)
make bootstrap    # 최초 1회
make up           # 10 → 20 → 30 → 40 순서로 apply
make down         # ArgoCD 앱 삭제 후 역순으로 destroy (작업이 끝나면 반드시 실행)
```
