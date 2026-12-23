# carts 서비스의 장바구니 테이블. 요청이 적은 실습 환경이라 On-Demand가 가장 싸다 (안 쓰면 저장 용량 요금만)
# 키 구조는 upstream DynamoDBCartService의 createTable 코드와 같게 맞춘다 (차트는 createTable=false로 둔다)
resource "aws_dynamodb_table" "carts" {
  name         = "${var.project}-carts"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  # 고객별 장바구니 조회(query)용. 앱이 인덱스 결과로 항목 전체를 쓰므로 ALL 프로젝션
  # provider 6.x 후반부터 GSI의 hash_key 인자는 deprecated라 key_schema 블록으로 키를 적는다
  global_secondary_index {
    name            = "idx_global_customerId"
    projection_type = "ALL"

    key_schema {
      attribute_name = "customerId"
      key_type       = "HASH"
    }
  }

  deletion_protection_enabled = false
}

# carts 파드(Pod Identity 역할 retail-carts)가 쓰는 액션만 허용한다
# 앱 코드가 쓰는 연산: getItem, putItem, updateItem, deleteItem(테이블), query(GSI). scan·테이블 관리 권한은 주지 않는다
data "aws_iam_policy_document" "carts_dynamodb" {
  statement {
    sid = "CartItems"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:DeleteItem",
    ]
    resources = [aws_dynamodb_table.carts.arn]
  }

  statement {
    sid       = "CartsByCustomer"
    actions   = ["dynamodb:Query"]
    resources = ["${aws_dynamodb_table.carts.arn}/index/idx_global_customerId"]
  }
}

# 역할은 20-eks가 만들고, 테이블을 아는 30-data가 권한을 붙인다 (테이블과 정책의 수명을 같이 가져간다)
resource "aws_iam_role_policy" "carts_dynamodb" {
  name   = "${var.project}-carts-dynamodb"
  role   = local.eks.carts_role_name
  policy = data.aws_iam_policy_document.carts_dynamodb.json
}
