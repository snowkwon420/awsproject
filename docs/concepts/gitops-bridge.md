---
title: "gitops-bridge"
type: concept
phase: 1
tags:
  - concept
  - gitops
  - argocd
  - terraform
updated: 2026-12-19
---

# GitOps Bridge

> 한 줄: **Terraform이 만든 값을 ArgoCD cluster secret의 annotation에 넣고, ApplicationSet이 그 값을 읽어 Helm values로 넘기는 패턴.**
> 관련: [ADR-011](../02-decision-log.md#adr-011) · [04-interface-contract](../04-interface-contract.md) §4 · [STAR 사례 1](../portfolio/star-stories.md#사례-1-재구축할-때마다-바뀌는-값을-git에-둘-수-없는-문제)

## 왜 필요한가
- GitOps는 "Git에 적힌 것이 곧 클러스터 상태"다. 그런데 어떤 값은 **Git에 미리 적을 수 없다.** 인프라를 만든 뒤에야 정해지기 때문이다.
  - 예: Amazon MQ 엔드포인트(`b-<uuid>...`), VPC ID, DB 엔드포인트
- 이 프로젝트는 작업할 때마다 지우고 다시 만든다. 이런 값을 values 파일에 적으면 재구축할 때마다 Git을 고쳐야 한다.
- Terraform(인프라 담당)과 ArgoCD(클러스터 안 담당) 사이에 **값을 건네주는 다리**가 필요하다 → 이름이 Bridge인 이유.

## 핵심
```
30-data output ──remote_state──▶ 40-platform ──▶ cluster secret (argocd ns)
                                                   labels:      environment=dev
                                                   annotations: orders_mq_endpoint=amqps://...:5671
                                                                aws_vpc_id=vpc-...
                                                        │
                           ApplicationSet (cluster generator) 가 읽음
                                                        ▼
                       Application(orders) helm values: rabbitmq.addresses = <annotation 값>
```
| 부품 | 역할 |
|---|---|
| **cluster secret** | ArgoCD가 "배포 대상 클러스터"를 등록하는 Secret. label `argocd.argoproj.io/secret-type: cluster`가 붙는다. 여기에 원하는 label/annotation을 더 달 수 있다 |
| **ApplicationSet** | Application을 템플릿으로 여러 개 찍어내는 리소스 |
| **cluster generator** | 등록된 클러스터(cluster secret)마다 Application을 만든다. secret의 `name`, `server`, `metadata.labels`, `metadata.annotations`를 템플릿 변수로 쓸 수 있다 |
| **selector** | `environment: dev` label이 붙은 클러스터만 고른다 |

- 왜 annotation인가: label 값은 길이와 문자 제한(63자, `:`/`/` 불가 등)이 있어 URL을 넣을 수 없다. annotation은 긴 문자열도 넣을 수 있다.
- Git에는 "어떤 annotation을 어느 values 키에 넣을지"라는 **배선**만 남고, 값은 런타임에 들어온다.

## 이 프로젝트에서 어디에 썼나
- 40-platform이 annotation 9개를 만든다: `aws_region`, `aws_account_id`, `aws_cluster_name`, `aws_vpc_id`, `catalog_db_endpoint`, `orders_db_endpoint`, `orders_mq_endpoint`, `carts_table_name`, `checkout_redis_endpoint` ([계약](../04-interface-contract.md) §4)
- `gitops/apps/retail-appset.yaml`(Wave 1에서 작성 예정)이 서비스 5개의 Application을 만들며 이 값을 넣는다
- LBC의 `vpcId`도 `aws_vpc_id` annotation으로 받는다
- 같은 방식이 AWS EKS Blueprints의 GitOps Bridge에서 쓰인다 (실무 패턴)

## 흔한 오해
- **"비밀번호도 annotation으로 넘기면 되겠네"** → 안 된다. annotation은 `kubectl get secret -o yaml`로 누구나(권한만 있으면) 평문으로 본다. 비밀번호는 Secrets Manager + ESO로 따로 간다 ([ADR-007](../02-decision-log.md#adr-007)). annotation에는 엔드포인트처럼 민감하지 않은 값만.
- **"Git에 값이 없으니 GitOps가 아니다"** → Git에는 원하는 상태의 *구조*가 있고, 환경마다 다른 값만 클러스터 메타데이터에서 온다. 다만 "지금 어떤 값이 들어갔는지"는 Git만 보고 알 수 없다는 단점은 맞다.
- **"템플릿 문법은 다 같다"** → ApplicationSet은 두 가지 문법이 있다. 기본(fasttemplate)은 `{{metadata.annotations.key}}`, `goTemplate: true`를 켜면 `{{ .metadata.annotations.key }}`처럼 앞에 점이 붙는다. 계약 문서는 앞의 형식으로 적혀 있으니 구현할 때 어느 쪽을 쓸지 맞춰야 한다 (확인 필요).

## 스스로 설명해 보기
- MQ 엔드포인트가 orders 파드 환경 변수에 들어가기까지 몇 단계를 거치나? ([퀴즈 Q10](../study/wave0-quiz.md#q10-gitops-bridge))
- annotation 키를 하나 추가하려면 어떤 파일들을 고쳐야 하나? (계약 표 → 40-platform → ApplicationSet)
