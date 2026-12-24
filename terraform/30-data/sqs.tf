# orders 주문 이벤트 큐 (ADR-015)
# Standard를 쓴다: 앱이 메시지마다 delaySeconds(10)을 주는데 FIFO는 메시지별 지연을 지원하지 않는다
# 소비자는 아직 없다 (upstream에 미구현). 메시지는 보관 기간(기본 4일) 동안 남는다
resource "aws_sqs_queue" "orders_events" {
  name = "${var.project}-orders-events"

  # 저장 시 암호화. SQS 관리형 키라 orders 역할에 KMS 권한이 필요 없다
  sqs_managed_sse_enabled = true
}

# orders 파드(Pod Identity 역할 retail-orders)가 쓰는 액션만 허용한다
# 앱(Spring Cloud AWS SqsTemplate)은 큐 이름으로 URL을 찾은 뒤(GetQueueUrl) 보낸다(SendMessage). 받기·삭제·큐 생성 권한은 주지 않는다
data "aws_iam_policy_document" "orders_sqs" {
  statement {
    sid       = "PublishOrderEvents"
    actions   = ["sqs:SendMessage", "sqs:GetQueueUrl"]
    resources = [aws_sqs_queue.orders_events.arn]
  }
}

# 역할은 20-eks가 만들고, 큐를 아는 30-data가 권한을 붙인다 (carts DynamoDB 정책과 같은 방식)
resource "aws_iam_role_policy" "orders_sqs" {
  name   = "${var.project}-orders-sqs"
  role   = local.eks.orders_role_name
  policy = data.aws_iam_policy_document.orders_sqs.json
}

# HTTPS가 아닌 요청은 거부한다 (state 버킷과 같은 TLS 강제, 전송 중 암호화)
data "aws_iam_policy_document" "orders_events_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["sqs:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [aws_sqs_queue.orders_events.arn]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_sqs_queue_policy" "orders_events" {
  queue_url = aws_sqs_queue.orders_events.id
  policy    = data.aws_iam_policy_document.orders_events_tls_only.json
}
