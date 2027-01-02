---
title: "TS-009-lbc-webhook-cert-outofsync"
type: troubleshooting
status: workaround   # 적용함, 재구축 후 확인 예정
phase: 2
tags:
  - troubleshooting
  - argocd
  - lbc
date: 2026-12-29
---

# TS-009 · LBC 앱이 OutOfSync: 차트가 웹훅 TLS 인증서를 렌더링할 때마다 새로 만든다

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-29 (리허설 drain 3 이후) |
| 영향 | 서비스 영향 없음. 다만 ArgoCD가 다시 sync하면 인증서와 webhook caBundle이 바뀌면서 웹훅이 잠깐 어긋날 수 있다 |

## 🚨 문제 상황
`aws-load-balancer-controller` Application만 `OutOfSync/Healthy`. 차이 리소스:

```text
Secret/kube-system/aws-load-balancer-tls
MutatingWebhookConfiguration//aws-load-balancer-webhook
ValidatingWebhookConfiguration//aws-load-balancer-webhook
```

## 🔍 원인 (추정)
LBC 차트는 cert-manager를 쓰지 않으면 Helm 렌더링 때 `genCA`로 인증서를 만든다. ArgoCD는 `helm template`으로 렌더링하므로 클러스터 조회(`lookup`)가 안 돼 매번 새 값이 나온다. drain으로 repo-server가 옮겨 가며 캐시가 비자 새 인증서로 다시 렌더링됐다.

## ✅ 대응 (2026-12-30 적용, 재구축 후 확인)
LBC Application에 `ignoreDifferences`(Secret `data`, webhook `clientConfig.caBundle`) + `syncOptions: RespectIgnoreDifferences=true`. 확인 방법: 재구축 후 drain을 해도 OutOfSync가 생기지 않는지

**복구 절차** (Secret과 caBundle이 어긋났을 때): 첫 sync가 중간에 실패해 retry가 다시 렌더링했거나 Secret을 손으로 지운 경우 Ingress·TGB 생성이 `x509: certificate signed by unknown authority`로 막힐 수 있다 (vingress 등 `failurePolicy: Fail`). → Secret `aws-load-balancer-tls`와 두 webhook configuration을 함께 지우고 sync한다 (한 번의 렌더링으로 다시 일치). 확인: Secret `ca.crt`와 webhook `caBundle` 비교
