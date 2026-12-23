---
title: "TS-draft-infra-data-mq-t3-micro-rabbitmq-unavailable"
type: troubleshooting
status: resolved   # workaround: in-cluster RabbitMQ (ADR-014)
phase: 1
tags:
  - troubleshooting
  - eks
  - amazon-mq
  - cost
date: 2026-12-23
---

# TS-draft · 서울 리전에서 RabbitMQ용 mq.t3.micro를 주문할 수 없다

| 항목 | 내용 |
|---|---|
| 발생일 | 2026-12-23 |
| 단계 | Phase 1 · terraform/30-data (Amazon MQ) |
| 영향 | 설계(§7, ADR-002)의 `mq.t3.micro SINGLE_INSTANCE`로는 브로커를 만들 수 없음. 최소 사양으로 바꾸면 MQ 비용이 약 5배 |
| 소요 시간 | 약 20분 (코드 작성 전 사양 조회 단계에서 발견, apply 실패는 아님) |
| 관련 작업 일지 | [2026-12-23-infra-data-data-layer](../worklog/2026-12-23-infra-data-data-layer.md) |

## 🚨 문제 상황
- 무엇을 하던 중이었나: 30-data 코드를 쓰기 전에 설계 사양이 서울 리전에서 실제로 제공되는지 읽기 전용 조회로 확인
- 기대한 결과: `mq.t3.micro`가 RabbitMQ `SINGLE_INSTANCE`로 조회됨
- 실제 결과: RabbitMQ로 필터하면 `mq.t3.micro`가 아예 나오지 않음

```text
$ aws mq describe-broker-instance-options --engine-type RABBITMQ --host-instance-type mq.t3.micro
{ "BrokerInstanceOptions": [] }

$ aws mq describe-broker-instance-options --host-instance-type mq.t3.micro \
    --query "BrokerInstanceOptions[].[EngineType,SupportedDeploymentModes[0],SupportedEngineVersions[0]]" --output text
ACTIVEMQ	SINGLE_INSTANCE	5.19

$ aws mq describe-broker-instance-options --engine-type RABBITMQ   # (요약)
mq.m5.large      ['SINGLE_INSTANCE', 'CLUSTER_MULTI_AZ'] ['3.13']
mq.m7g.medium    ['SINGLE_INSTANCE', 'CLUSTER_MULTI_AZ'] ['4.3', '4.2', '3.13']
mq.m7g.large ... (이하 더 큰 타입)
```

## 🔍 원인 분석
| # | 가설 | 확인 방법 (명령) | 결과 |
|---|---|---|---|
| 1 | 서울 리전에만 없는 것 | 같은 조회를 `--region us-east-1`로 실행 | ❌ 아님. us-east-1도 `mq.t3.micro`는 ACTIVEMQ만 |
| 2 | 가격표에도 사라졌다 | `aws pricing get-products --service-code AmazonMQ` (regionCode=ap-northeast-2) | ❌ 아님. `t3.micro RabbitMQ Single-AZ $0.0338/h` 항목이 아직 있다 |
| 3 | RabbitMQ 엔진에서 t3.micro 신규 생성이 더 이상 지원되지 않는다 (지원 엔진 버전 3.13/4.x가 t3.micro를 지원하지 않음) | `describe-broker-instance-options --engine-type RABBITMQ` 전체 목록 | ✅ 맞음. RabbitMQ 주문 가능 최소 타입은 `mq.m7g.medium` |

**근본 원인**: Amazon MQ for RabbitMQ에서 현재 지원하는 엔진 버전(3.13, 4.2, 4.3)은 `mq.t3.micro`에서 주문할 수 없다. 설계 당시 참고한 정보(upstream·블로그의 "t3.micro로 저렴하게")가 지금 기준으로는 오래된 것이었다. 가격표(Pricing API)는 기존 브로커 과금용으로 항목이 남아 있어서, 가격표만 보면 아직 쓸 수 있는 것처럼 보인다.

## ✅ 해결 (workaround: 클러스터 안 RabbitMQ, ADR-014)
- 1차 대응: 사양을 임의로 올리지 않고 인스턴스 타입을 **기본값 없는 변수**(`mq_host_instance_type`, validation으로 `mq.m7g.*`/`mq.m5.*`만 허용)로 빼서 사용자 결정을 기다렸다. 대안 A~D와 비용은 작업 일지의 "Amazon MQ 대안" 표
- 사용자 결정: **B안**. Amazon MQ를 쓰지 않고 orders 차트의 `rabbitmq.create: true`로 클러스터 안에서 RabbitMQ를 띄운다 (ADR-014, 계약 §2 갱신)
- 30-data에서 제거: `mq.tf`(`aws_mq_broker.orders`), `retail-mq` SG, `retail/orders-mq` 시크릿과 `random_password`, `orders_mq_endpoint` output, `mq_host_instance_type` 변수, `terraform.tfvars.example`

```hcl
# main.tf: SG 대상에서 mq(5671) 제거
data_ports = {
  mysql    = 3306
  postgres = 5432
  valkey   = 6379
}
```

- 해결 확인 방법: `terraform validate` 성공, `tflint` exit 0, `grep -rn aws_mq terraform/30-data` 결과 없음. 30-data에 필수 입력 변수가 없어 `make 30-data`가 멈추지 않는다
- 남는 트레이드오프: 클러스터 안 RabbitMQ는 관리형이 아니고(5672 평문), 노드 교체·Spot 회수 때 메시지가 유실될 수 있다 → Phase 2 측정 때 함께 본다

## 🛡 재발 방지
- 설계 사양은 **가격표가 아니라 주문 가능 옵션 API**(`describe-orderable-db-instance-options`, `describe-broker-instance-options`, `describe-cache-engine-versions`)로 확인한다
- validation 블록으로 RabbitMQ에서 주문 불가능한 타입을 plan 단계에서 막았다
- `docs/03-cost-guardrails.md`와 ADR-002의 MQ 항목은 메인이 ADR-014로 갱신했다

## 📚 배운 점
- 클라우드 사양 정보는 빨리 낡는다. 설계 문서에 적은 "가장 싼 사양"은 구현 직전에 다시 조회해야 한다
- 가격표에 있어도 만들 수 없을 수 있다 (기존 고객 과금용 항목)
- 비용이 크게 바뀌는 결정은 코드 기본값으로 숨기지 말고, 기본값 없는 변수 + 문서로 사람에게 넘긴다
