---
title: "troubleshooting-index"
type: moc
tags:
  - troubleshooting
  - eks
updated: 2026-12-29
---

# 트러블슈팅 인덱스

새 문서는 레포의 `docs/_templates/troubleshooting.md`를 복사해 `TS-<번호>-<slug>.md`로 만든다.

| # | 요약 | Phase | 분류 | 상태 | 발생일 |
|---|---|---|---|---|---|
| [TS-001](TS-001-free-plan-blocks-identity-center.md) | Identity Center를 열면 "Complete your account setup" (무료 플랜 제한) | 0 | iam | resolved | 2026-12-22 |
| [TS-002](TS-002-terraform-no-credentials-imds.md) | terraform plan: "No valid credential sources found" (EC2 IMDS) | 0 | terraform | resolved | 2026-12-23 |
| [TS-003](TS-003-mq-t3-micro-rabbitmq-unavailable.md) | 서울 리전에서 RabbitMQ용 mq.t3.micro를 주문할 수 없다 | 1 | data · cost | resolved | 2026-12-23 |
| [TS-004](TS-004-pdb-min-max-both.md) | upstream 차트에 maxUnavailable만 넣었더니 PDB에 minAvailable까지 같이 렌더링됨 | 1 | gitops | resolved | 2026-12-23 |
| [TS-005](TS-005-appset-haskey-map-string-string.md) | retail ApplicationSet이 앱을 하나도 만들지 않음 (hasKey 타입 에러) | 1 | gitops | resolved | 2026-12-24 |
| [TS-006](TS-006-kps-prometheus-finalizer-stuck.md) | make down: kube-prometheus-stack 앱 삭제가 끝나지 않음 (Prometheus CR finalizer) | 1 | gitops · cost | resolved | 2026-12-24 |
| [TS-007](TS-007-chart-no-prestop.md) | upstream 차트 1.6.3에 preStop·grace·liveness 값이 없어 종료 경쟁(502)을 values로 막을 수 없음 | 2 | app · eks | workaround | 2026-12-29 |
| [TS-008](TS-008-layer-tag-depends-on-cwd.md) | `terraform -chdir`로 plan하면 Layer 태그가 바뀌고 blue 노드 롤링 교체가 잡힘 | 2 | terraform | resolved | 2026-12-29 |
| [TS-009](TS-009-lbc-webhook-cert-outofsync.md) | LBC 앱 OutOfSync: 웹훅 TLS 인증서가 렌더링마다 바뀜 | 2 | gitops | workaround | 2026-12-29 |
| [TS-010](TS-010-monitor-grep-escaped-json.md) | 리허설 실시간 감시가 k6 오류를 못 잡음 (이스케이프된 JSON) | 2 | tooling | resolved | 2026-12-29 |

분류: `terraform` · `network` · `eks` · `iam` · `data` · `gitops` · `app` · `cost`
