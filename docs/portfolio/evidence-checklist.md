---
title: "evidence-checklist"
type: portfolio
tags:
  - portfolio
  - eks
  - evidence
updated: 2026-12-19
---

# 증빙 체크리스트

> 포트폴리오의 신뢰는 **증빙**에서 나온다. "했다"가 아니라 "여기 결과가 있다"를 보여 줘야 한다.
> 이 프로젝트는 비용 때문에 작업이 끝나면 `make down`으로 모두 내린다. **내리고 나면 다시 찍을 수 없는 것**이 많으므로 ⚠ 표시 항목은 `make down` 전에 반드시 챙긴다.

## 저장 규칙
- 경로: `docs/assets/phaseN/<날짜>-<무엇>.<확장자>` (예: `docs/assets/phase1/2026-12-20-kubectl-get-nodes.txt`)
- 명령 출력은 스크린샷보다 **텍스트 파일**로 남긴다 (검색 가능, 용량 작음). 화면이 필요한 것만 PNG
- **올리기 전에 가린다**: AWS 계정 ID, 내 IP(`admin_cidrs`), 이메일, 비밀번호, ArgoCD 초기 비밀번호, 토큰
  - 예: `sed -E 's/[0-9]{12}/<ACCOUNT_ID>/g' out.txt > docs/assets/phase1/...`
- 증빙을 남기면 해당 작업 일지에서 링크한다

범례: ⚠ = 리소스를 내리기 전에 챙길 것 · 📝 = 리소스 없이도 언제든 남길 수 있는 것

---

## Wave 0 (설계) — 경로 `docs/assets/phase0/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| ✅ 📝 | 설계 문서, ADR 11개, 인터페이스 계약 | Git 커밋 `c9ae3c5`, `b4ccf63` | (레포 자체가 증빙) |
| [ ] 📝 | 에이전트 안전장치가 실제로 막는지 | 에이전트 세션에서 `terraform apply`가 거부되는 화면 | `phase0/agent-deny.png` |
| [ ] 📝 | 레포 구조 | `tree -L 2 -I '.git\|.terraform'` | `phase0/repo-tree.txt` |

## Phase 0 (준비) — 경로 `docs/assets/phase0/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| [ ] 📝 | 자격 증명 설정 확인 (계정 ID 가림) | `aws sts get-caller-identity` | `phase0/sts-identity.txt` |
| [ ] 📝 | 도구 버전 | `terraform version; aws --version; kubectl version --client; helm version; docker --version` | `phase0/tool-versions.txt` |
| [ ] 📝 | Budgets 알림 $50/$100 | Budgets 콘솔 화면 | `phase0/budgets.png` |
| [ ] 📝 | 버전 선택 근거 (N-1) | `aws eks describe-cluster-versions --region ap-northeast-2 --query 'clusterVersions[].[clusterVersion,status,endOfStandardSupportDate]' --output table` | `phase0/eks-versions.txt` |
| [ ] 📝 | bootstrap 결과 (상시 유지) | `terraform -chdir=terraform/bootstrap output`, S3·ECR 콘솔 | `phase0/bootstrap-output.txt` |

## Wave 1 (코드 작성) — 경로 `docs/assets/phase1/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| [ ] 📝 | 모든 레이어 정적 검증 통과 | 레이어마다 `terraform fmt -check && terraform init -backend=false && terraform validate` | `phase1/validate.txt` |
| [ ] 📝 | gitops 매니페스트 렌더링 | `helm template` / `kubectl kustomize` 출력 일부 | `phase1/render.txt` |
| [ ] 📝 | reviewer 리포트와 수정 내역 | 리뷰 결과 요약, 고친 커밋 | `phase1/review.md` 또는 작업 일지 링크 |
| [ ] 📝 | 고정한 모듈·차트 버전과 이유 | 에이전트 작업 일지에서 모아 표로 | 작업 일지 링크 |

## Wave 2 / Phase 1 (구축) — 경로 `docs/assets/phase1/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| [ ] ⚠ | 레이어별 apply 결과와 소요 시간 | `time make 10-network` 등 출력 끝부분 | `phase1/apply-<layer>.txt` |
| [ ] ⚠ | arm64 노드 3대 Ready, AZ 분산 | `kubectl get nodes -L kubernetes.io/arch,topology.kubernetes.io/zone,eks.amazonaws.com/capacityType` | `phase1/nodes.txt` |
| [ ] ⚠ | EKS 버전과 애드온 | `aws eks describe-cluster --name retail-eks --query cluster.version`, `aws eks list-addons --cluster-name retail-eks` | `phase1/eks-version-addons.txt` |
| [ ] ⚠ | ArgoCD 앱 전부 Synced/Healthy | ArgoCD UI 화면, `kubectl get applications -n argocd` | `phase1/argocd-apps.png`, `.txt` |
| [ ] ⚠ | GitOps Bridge 동작 (annotation → values) | `kubectl get secret -n argocd -l argocd.argoproj.io/secret-type=cluster -o yaml`의 annotations 부분 (계정 ID 가림) | `phase1/cluster-secret-annotations.txt` |
| [ ] ⚠ | 모든 앱 파드 replicas 2, 다른 노드에 분산 | `kubectl get pods -A -o wide -l 'app.kubernetes.io/component=service'` (라벨은 구축 때 확인 필요) | `phase1/pods-wide.txt` |
| [ ] ⚠ | PDB 적용 | `kubectl get pdb -A` | `phase1/pdb.txt` |
| [ ] ⚠ | Pod Identity 연결 | `aws eks list-pod-identity-associations --cluster-name retail-eks` | `phase1/pod-identity.txt` |
| [ ] ⚠ | ESO가 만든 Secret (값 말고 존재만) | `kubectl get externalsecret -A`, `kubectl get secret -n catalog catalog-db` | `phase1/eso.txt` |
| [ ] ⚠ | **E2E: ALB 주소로 접속 → 상품 → 장바구니 → 주문 완료** | 브라우저 화면 3~4장 (주문 완료 화면 필수) | `phase1/e2e-*.png` |
| [ ] ⚠ | 주문이 DB에 저장됨 | orders 파드에서 `psql`로 orders 테이블 조회 (방법은 구축 때 정리) | `phase1/orders-db.txt` |
| [ ] ⚠ | ALB 1개만 생성됨 | `aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'` | `phase1/alb.txt` |
| [ ] ⚠ | **재구축 30분 기준** | `time make down && time make up` + E2E 재확인 시각 | `phase1/rebuild-time.txt` |
| [ ] 📝 | 내린 뒤 고아 리소스 없음 | `aws elbv2 describe-load-balancers`, `aws ec2 describe-volumes --filters Name=tag:Project,Values=retail`, ENI 조회 | `phase1/after-down.txt` |
| [ ] 📝 | 실제 비용 | Cost Explorer 일별 서비스별 화면 (구축 다음 날 이후, 반영까지 하루 정도 걸림) | `phase1/cost-explorer.png` |

## Wave 3 / Phase 2 (무중단 클러스터 패치) — 경로 `docs/assets/phase2/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| [ ] ⚠ | 업그레이드 전 사전 점검 | EKS Upgrade Insights 화면 또는 `aws eks list-insights --cluster-name retail-eks` | `phase2/insights.txt` |
| [ ] ⚠ | 업그레이드 전·후 버전 | `aws eks describe-cluster ... --query cluster.version`, `kubectl get nodes` (KUBELET 버전) | `phase2/version-before.txt`, `version-after.txt` |
| [ ] ⚠ | 노드 그룹 Blue/Green 교체 과정 | `kubectl get nodes -w` 출력, drain 로그 | `phase2/node-swap.txt` |
| [ ] ⚠ | **k6 결과 요약 (5xx 건수, p95)** | `k6 run --summary-export=... loadtest/scenario.js` | `phase2/k6-summary.json` |
| [ ] ⚠ | 업그레이드 시간대의 지연·에러 그래프 | Grafana 패널 또는 CloudWatch ALB `HTTPCode_Target_5XX_Count` | `phase2/grafana-*.png` |
| [ ] ⚠ | Spot 회수 이벤트가 있었는지 | `kubectl get events -A --field-selector reason=...` (이벤트 이름은 확인 필요), 없으면 "없음" 기록 | `phase2/spot-events.txt` |
| [ ] 📝 | 결과 리포트와 런북 | `docs/runbooks/` 링크 | 작업 일지 링크 |

> Prometheus 보존 기간은 3일이고 PV는 클러스터와 함께 사라진다. 그래프는 **측정 직후에** 캡처한다.

## Wave 3 / Phase 3 (무중단 배포) — 경로 `docs/assets/phase3/`
| | 무엇을 | 어떻게 | 파일 |
|---|---|---|---|
| [ ] 📝 | GHA 파이프라인 성공 (OIDC, 스캔, ECR push, 태그 PR) | Actions 실행 화면, 생성된 PR 링크 | `phase3/gha-run.png` |
| [ ] ⚠ | 정상 버전 카나리 단계별 진행 → 자동 승격 | `kubectl argo rollouts get rollout ui -n ui --watch` 출력, Rollouts 대시보드 | `phase3/promote.txt` |
| [ ] ⚠ | 버그 버전 → AnalysisRun 실패 → 자동 롤백 | `kubectl get analysisrun -n <ns>`, 롤아웃 이벤트 | `phase3/rollback.txt` |
| [ ] ⚠ | ALB 가중치가 실제로 바뀐 것 | ALB 리스너 규칙 화면 또는 `aws elbv2 describe-rules` | `phase3/alb-weights.png` |
| [ ] ⚠ | 두 경우의 k6 결과 | k6 summary | `phase3/k6-promote.json`, `k6-rollback.json` |
| [ ] 📝 | ECR 이미지와 lifecycle 정책 | `aws ecr describe-images --repository-name retail-store-sample-ui` | `phase3/ecr.txt` |

## 회고 때 (Phase마다)
- [ ] 위 증빙을 [포트폴리오 첫 화면](README.md)의 성과 표에 옮겨 적는다
- [ ] `docs/retrospective/phaseN-retrospective.md` 작성 (Top 3 문제, 설계와 달라진 점)
