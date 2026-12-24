---
title: "2026-12-24-sqs-orders"
type: worklog
phase: 1
author: snowkwon
tags:
  - worklog
  - sqs
  - adr
date: 2026-12-24
---

# 2026-12-24 · orders 메시징을 SQS로 전환 (ADR-015)

## 🎯 목표
- 클러스터 안 RabbitMQ(ADR-014)를 SQS로 바꿀 타당한 근거가 있는지 분석하고, 있으면 구현

## 🔍 분석 (근거는 upstream 코드)
| 발견 | 위치 | 의미 |
|---|---|---|
| orders는 `sqs` provider를 지원 | `messaging/sqs/SqsMessagingProvider.java` | ADR-014 때 놓친 선택지 |
| 이벤트를 요청 안에서 동기 전송 | `OrdersEventHandler` `@TransactionalEventListener` + sync template | 브로커 가용성 = 주문 API 가용성 |
| RabbitMQ 큐가 non-durable | `RabbitMQMessagingConfig` `new Queue(..., false)` | 브로커 재시작 = 메시지 유실 (emptyDir까지 이중) |
| 메시지별 10초 지연 | `delaySeconds(10)` | FIFO 불가 → Standard |
| 리전·자격 증명은 기본 체인 | `SqsAsyncClient.builder().build()` | carts처럼 `AWS_REGION` 주입 + Pod Identity |
| 차트 1.6.3에 SQS 키 없음 | `templates/configmap.yml` | service-extras가 orders-config를 만든다 |

서울 SQS Standard: $0.40 / 100만 요청 (Pricing API) → 실습 규모 사실상 $0

## 🛠 한 일
| 레이어 | 변경 |
|---|---|
| 20-eks | Pod Identity 역할 `retail-orders` (`orders/orders`), output `orders_role_name` |
| 30-data | `sqs.tf`: 큐 `retail-orders-events`(SSE-SQS) + orders 역할에 `SendMessage`·`GetQueueUrl`, output `orders_queue_name` |
| 40-platform | annotation `orders_queue_name` |
| gitops | orders `messaging.provider: sqs`, `configMap.create: false`, `rabbitmq.create: false`, 빈 RabbitMQ Secret 제거 / service-extras `orders-config` / ApplicationSet에 큐 이름·DB 엔드포인트 전달 |
| 문서 | ADR-015 (ADR-014 대체), 계약 §2·§3·§4, 설계 §3·§7·§8·§15, 비용 |

## ✅ 검증 (apply 전)
- `terraform validate`: 20-eks, 30-data, 40-platform Success / tflint 통과
- `helm template` orders 1.6.3: Deployment envFrom = `orders-db` Secret + `orders-config` ConfigMap, RabbitMQ 관련 객체 0
- service-extras: orders → ConfigMap 6키, carts 그대로, ui는 아무것도 렌더링하지 않음, 큐 이름 누락 시 `required` 에러
- ApplicationSet 새 필드: Go template + `map[string]string`로 렌더링 (TS-005 교훈) → 있으면 값, 없으면 `map has no entry` 에러

## 📚 배운 것
- **인프라 대안을 고르기 전에 앱이 무엇을 지원하는지 먼저 본다.** ADR-014는 "MQ 사양" 문제를 MQ 안에서만 풀었다.
- **동기 의존성은 가용성을 전파한다**: 주문 요청이 브로커 전송을 기다리면 브로커의 장애가 그대로 주문 5xx가 된다. Phase 2 측정을 지키려면 이런 경로를 먼저 없앤다.
- **SQS FIFO는 메시지별 지연을 지원하지 않는다** → 앱 동작 하나가 큐 종류를 정한다.

## 🔎 리뷰 (reviewer, 차단 없음)
- 앱 동작 확인: 환경 변수 바인딩, IAM 2개 충분(`QueueNotFoundStrategy.CREATE`는 큐가 없을 때만 → AccessDenied로 안전하게 실패), SDK 2.29.52(Pod Identity 지원), 차트 1.6.3 렌더링
- 반영: 인라인 정책 리스크에 orders 추가, 낡은 MQ 문구 정리, E2E 기준에 SQS 메시지 확인 추가, SQS 큐 정책으로 TLS 강제
- **병합 순서 주의**: gitops는 `main`을 따라간다. 클러스터가 떠 있을 때는 20 → 30 → 40 apply로 annotation을 먼저 만든 뒤 병합해야 한다. 아니면 `missingkey=error`로 ApplicationSet 전체 갱신이 멈춘다 (지금은 클러스터가 내려가 있어 안전)
- 참고: 같은 이름의 SQS 큐는 삭제 후 60초 안에 다시 만들 수 없다 (`QueueDeletedRecently`)

## ✅ apply 후 확인 (2026-12-24, `make up-timed` 28분 23초)
- [x] orders 로그 `Creating SQS messaging provider`, 리전/자격 증명 에러 0
- [x] 주문 `500b08f2-...` → SQS `ApproximateNumberOfMessages` 1, 메시지 본문의 주문 ID가 DB와 같음
- [x] orders 재시작 0, RabbitMQ 리소스 0

→ ADR-015 구현 완료. 증빙: [e2e-check.txt](../assets/phase1/e2e-check.txt)
