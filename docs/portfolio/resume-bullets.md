---
title: "resume-bullets"
type: portfolio
status: draft
tags:
  - portfolio
  - resume
updated: 2026-12-19
---

# 이력서 문장 초안

> 형식: **동사 + 무엇을 + 어떻게 + 수치 결과**. 수치는 측정 전이라 `<측정 후 기입>`으로 둔다.
> 규칙: 증빙이 없는 문장은 이력서에 넣지 않는다. 결과가 목표에 못 미치면 실제 값을 쓰고, 면접에서 이유를 설명한다 (예: "5xx 3건 → 원인은 preStop 누락, 보완 후 0건").
> 증빙 위치는 [evidence-checklist](evidence-checklist.md).

## 구축 (Phase 1)

1. **Terraform으로 EKS와 관리형 백엔드(RDS ×2, DynamoDB, ElastiCache, Amazon MQ)를 5개 레이어로 나눠 코드화하고, 전체 재구축 시간을 `<측정 후 기입>`분으로 만들었다.**
   - 채울 증빙: `phase1/rebuild-time.txt` (`time make down && time make up` + E2E 확인 시각)

2. **재구축 때마다 바뀌는 엔드포인트를 ArgoCD cluster secret annotation으로 전달하는 GitOps Bridge 패턴을 적용해, 재구축 후 Git 수정을 0건으로 만들었다.**
   - 채울 증빙: 재구축 전·후 `git log` (values 변경 커밋이 없음), `phase1/cluster-secret-annotations.txt`
   - 주의: "0건"은 재구축을 실제로 해 보고 확인한 뒤에만 쓴다

3. **Graviton Spot 노드, NAT 1개, Gateway 엔드포인트, 레이어별 on/off 운영으로 실습 환경 비용을 시간당 `<측정 후 기입>`달러, 월 `<측정 후 기입>`달러로 관리했다.**
   - 채울 증빙: `phase1/cost-explorer.png`. 비교 기준(예: On-Demand·NAT 3개였다면)은 AWS 요금표로 계산하고 계산식을 남긴다

4. **IRSA 대신 EKS Pod Identity와 External Secrets Operator를 써서 Git과 이미지에 장기 자격 증명과 비밀번호를 하나도 두지 않았다.**
   - 채울 증빙: `phase1/pod-identity.txt`, `phase1/eso.txt`, 레포 secret 검색 결과(예: `git grep -i password`에 값 없음)

## 무중단 클러스터 패치 (Phase 2)

5. **EKS `<버전 N-1>` → `<버전 N>` 업그레이드를 컨트롤 플레인 → 애드온 → Blue/Green 노드 그룹 교체 순서로 진행하며, k6 부하 중 5xx `<측정 후 기입>`건, p95 `<측정 후 기입>`ms를 기록했다.**
   - 채울 증빙: `phase2/k6-summary.json`, `phase2/version-before.txt`, `version-after.txt`, Grafana 그래프

6. **upstream 차트 기본값(replicas 1, PDB 꺼짐)을 설계 단계에서 찾아 replicas 2, PDB maxUnavailable 1, AZ 분산, preStop을 표준 values로 만들었다.**
   - 채울 증빙: `gitops/apps/values/*.yaml`, `phase1/pdb.txt`, `phase1/pods-wide.txt`
   - 이 문장은 결과 수치 없이도 쓸 수 있다. 단, 5번 결과와 함께 써야 설득력이 있다

7. **업그레이드 사전 점검(Upgrade Insights, 사용 중단 API)부터 노드 교체까지 런북으로 정리해 `<측정 후 기입>`분 안에 반복 가능하게 만들었다.**
   - 채울 증빙: `docs/runbooks/` 링크, `phase2/insights.txt`, 단계별 시각

## 무중단 배포 (Phase 3)

8. **GitHub Actions(OIDC) → ECR → GitOps PR → ArgoCD → Argo Rollouts ALB 카나리 파이프라인을 만들어, 버그 버전을 `<측정 후 기입>`분 안에 자동 롤백하고 그동안 5xx를 `<측정 후 기입>`건으로 막았다.**
   - 채울 증빙: `phase3/rollback.txt`, `phase3/k6-rollback.json`, AnalysisRun 결과

9. **Prometheus 에러율과 p95를 기준으로 하는 AnalysisTemplate으로 정상 버전은 사람 개입 없이 승격되게 했다 (승격 소요 `<측정 후 기입>`분).**
   - 채울 증빙: `phase3/promote.txt`, `phase3/k6-promote.json`

## 작업 방식

10. **AI 코딩 에이전트 7개에 역할별 쓰기 경로와 인터페이스 계약을 주고 git worktree에서 병렬로 작업시키되, apply·destroy·push는 권한 설정으로 막아 비용이 드는 실행은 직접 통제했다.**
    - 채울 증빙: [05-agent-workflow](../05-agent-workflow.md), `.claude/settings.json`, `phase0/agent-deny.png`
    - 면접에서 "AI가 다 한 것 아니냐"는 질문이 나올 수 있다 → 직접 설계·검토·실행한 부분을 구체적으로 말할 수 있어야 한다 ([interview](../study/interview.md) Q12)

## 쓰지 않을 표현
- "대규모", "고가용성 보장" (Single-AZ 실습 환경이다)
- 측정하지 않은 "N% 절감" (비교 기준과 계산식이 없으면 쓰지 않는다)
- "무중단 달성" 단독 (조건: 어떤 부하, 몇 분 동안, 5xx 몇 건인지 함께)
