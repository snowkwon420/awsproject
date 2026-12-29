# loadtest

Phase 2(무중단 클러스터 패치)에서 업그레이드가 진행되는 동안 ui(ALB)로 사용자 흐름을 계속 보내서 **5xx가 나는지, 지연이 얼마나 느는지**를 잰다.
Phase 3(무중단 배포)에서도 같은 스크립트를 쓴다.

**k6 2.4.0에서 검증** (`k6 inspect`, 존재하지 않는 주소로 1 VU·1회 실행, 로컬 HTTP 서버의 501 응답으로 5xx 집계 경로 확인, 실패 시 바퀴 중단 확인. 2026-12-29)

| 파일 | 역할 |
|---|---|
| `scenario.js` | k6 시나리오: 홈 → 상품 목록 → 상품 상세 → 장바구니 담기 → 체크아웃(배송지 → 배송 방법 → 결제) → 주문 완료 |
| `run.sh` | 실행 래퍼: RUN_ID로 결과 파일 이름을 맞추고 `results/`에 남긴다 |
| `mark.sh` | 업그레이드 단계 시각을 같은 RUN_ID의 이벤트 로그에 남긴다 |
| `results/` | 결과 (gitignore). 작업 일지에는 `*-report.md` 내용만 옮긴다 |

## 1. 설치

```bash
brew install k6          # macOS
k6 version               # k6 v2.4.0 에서 검증
```

다른 OS는 https://grafana.com/docs/k6/latest/set-up/install-k6/ 참고.

## 2. 시나리오

경로와 폼 필드는 upstream `retail-store-sample-app` **v1.6.3** ui 소스에서 확인했다 (추측 아님).

| 단계 (`step` 태그) | 요청 | 근거 (upstream `src/ui`) | 성공 판정 |
|---|---|---|---|
| `home` | `GET /` | `HomeController` | 200 |
| `catalog` | `GET /catalog` | `CatalogController` | 200. 본문에서 `/catalog/<uuid>` 링크를 뽑아 상품 하나를 고른다 (실패하면 upstream load-generator의 상품 ID 목록) |
| `product` | `GET /catalog/{id}` | `CatalogController`, `detail.html` | 200 + 장바구니 폼(`name="productId"`) |
| `cart_add` | `POST /cart` `productId`, `quantity=1` | `CartController`, `CartChangeRequest` | `redirect:/cart`를 따라가 200 |
| `checkout` | `GET /checkout` | `CheckoutController` | 200 |
| `checkout_shipping` | `POST /checkout` `firstName, lastName, email, address1, address2, city, state, zipCode` | `ShippingAddressRequest` (state `[A-Z]{2}`, zip `[0-9]{5}`) | 200 + 배송 방법 폼 |
| `checkout_delivery` | `POST /checkout/delivery` `token` | `CheckoutDeliveryMethodRequest`, `checkout-delivery.html` | 200 + 결제 폼. token은 응답의 라디오 값 (없으면 `priority-mail`) |
| `checkout_payment` | `POST /checkout/payment` `cardHolder, cardNumber, expiryDate, cvc` | `PaymentDetailsRequest` | 200 + `Order ID` (`order.html`) |

- 세션은 쿠키 `SESSIONID`(`SessionIDWebFilter`)로 유지된다. k6는 **반복마다 쿠키를 비우므로** 매 바퀴가 새 장바구니로 시작한다.
- 단계 사이에 `THINK`초(기본 1초) 쉰다 → 한 바퀴 약 9~10초, 요청 8개. **5 VU ≈ 4 req/s, 10 VU ≈ 8 req/s** (낮은 부하. 목적은 성능 한계가 아니라 업그레이드 중 오류 검출).
- 주문이 바퀴마다 1건 생긴다 (5 VU × 90분 ≈ 2,700건 → RDS orders, SQS 메시지. SQS 요금은 $0.40/100만 요청이라 무시할 수준, 큐 보관 4일).
- **한 단계가 실패하면 그 바퀴를 바로 멈춘다** (`flow_success`에 실패 1, `step_failures`에 그 단계 태그로 1). 장바구니 담기가 실패했는데 체크아웃을 계속하면 원래 오류 1건이 뒤 단계의 4xx/5xx로 불어나서 건수가 부풀려지기 때문이다. 그래서 `http_5xx` 건수 ≈ "실제로 실패한 사용자 요청 수"다.
- DNS: `options.dns = { ttl: '1m', select: 'roundRobin', policy: 'preferIPv4' }`. ALB는 부하·유지보수에 따라 **뒤의 IP(노드)가 바뀌고**, 옛 IP는 곧 응답하지 않는다. k6가 처음 받은 IP를 오래 붙들고 있으면 ALB가 아니라 k6 때문에 연결 오류가 날 수 있어서 1분마다 다시 조회하고, 받은 IP를 돌아가며 쓴다(한 IP에 몰리지 않게). ALB가 IPv4만 쓰므로 IPv4 우선.
- 요청 타임아웃은 10초 (k6 기본 60초면 매달린 연결 하나가 VU를 오래 묶는다). 10초를 넘기면 status 0(연결 오류)으로 센다.
- k6는 HTML 안의 css/js/이미지를 받지 않는다 → ui 페이지 요청만 잰다.

## 3. 실행

```bash
# ALB 주소 (재구축마다 바뀐다)
export BASE_URL="http://$(kubectl -n ui get ingress ui -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

# 1) 흐름 확인: 1 VU 1회. 판정 PASS, 완료 주문 1이어야 본 측정을 시작한다
MODE=smoke loadtest/run.sh smoke

# 2) 기준선(baseline): 업그레이드 없이 10분. 여기서 나온 p95로 P95_MS를 정한다
DURATION=10m loadtest/run.sh baseline

# 3) 업그레이드 측정: 런북이 끝날 때까지 (기본 5 VU, 90분). 다른 터미널에서 런북을 진행한다
DURATION=120m loadtest/run.sh upgrade-1.37
#    → 처음 출력되는 RUN_ID로 단계 시각을 남긴다
loadtest/mark.sh <RUN_ID> "control plane 1.37 apply 시작"
```

| 환경 변수 | 기본값 | 뜻 |
|---|---|---|
| `BASE_URL` | (필수) | `http://<ALB DNS>`. ALB는 `inbound-cidrs`로 내 IP만 허용하므로 **노트북 공인 IP가 바뀌면 전부 status 0**이 된다 (카페·핫스팟 전환 주의) |
| `MODE` | `soak` | `soak`: `constant-vus` / `smoke`: 1 VU 1회 |
| `VUS` | `5` | 동시 사용자. **20을 넘기면 `run.sh`가 거부**한다 (목적은 오류 검출이지 부하 시험이 아니다. 작은 Spot 노드에 큰 부하를 걸면 원인을 구분할 수 없다). 꼭 필요하면 `FORCE=1` |
| `DURATION` | `90m` | 업그레이드 예상 시간(약 60분) + 앞뒤 여유. 모자라면 늘려서 다시 시작하지 말고 처음부터 넉넉히 준다 |
| `THINK` | `1` | 단계 사이 쉬는 시간(초) |
| `P95_MS` | `1000` | p95 지연 임계값(ms). 기준선 p95의 2배 정도로 정한다 |

종료 코드: `0` = 모든 threshold 통과, `99` = threshold 실패, `105` = 사용자 중단(Ctrl+C. 그래도 `handleSummary`가 돌아서 결과 파일은 저장된다), `2` = `run.sh` 가드(VUS > 20).

## 4. 결과 파일 (`loadtest/results/`, gitignore)

| 파일 | 내용 | 용도 |
|---|---|---|
| `<RUN_ID>-report.md` | 판정, 요청 수, 5xx, 연결 오류, 흐름 성공률, 단계 실패, 주문 수, p50/p95/p99, threshold 표 | **작업 일지·결과 리포트에 붙인다** |
| `<RUN_ID>-summary.json` | k6 요약 데이터 전체 (`handleSummary`) | 재분석 |
| `<RUN_ID>-console.log` | k6 콘솔 출력. 5xx·연결 오류마다 JSON 한 줄 (`t`(UTC), `step`, `status`, `error`, `server`) | 오류가 **언제, 어느 단계에서** 났는지. `server: awselb/2.0`이면 ALB가 만든 응답(502/503/504) |
| `<RUN_ID>-raw.json.gz` | 모든 샘플의 시계열 (`--out json`). 시각은 로컬 시간대(+09:00) | 분 단위 그래프 |
| `<RUN_ID>-events.log` | `run.sh`의 시작/끝과 `mark.sh`로 남긴 단계 시각 (UTC) | 오류 시각과 맞춰 본다 |

자주 쓰는 분석:

```bash
cd loadtest/results
# 5xx·연결 오류를 시각순으로 (UTC)
grep -h '"status"' <RUN_ID>-console.log | sed 's/.*msg="//; s/" source=console//; s/\\"/"/g'
# 분 단위 5xx 개수 (raw는 +09:00)
gzcat <RUN_ID>-raw.json.gz | jq -r 'select(.type=="Point" and .metric=="http_5xx") | .data.time[0:16]' | sort | uniq -c
# 분 단위 p95에 가까운 값 보기: 단계별 최대 지연
gzcat <RUN_ID>-raw.json.gz | jq -r 'select(.type=="Point" and .metric=="http_req_duration") | [.data.time[0:16], .data.tags.step, .data.value] | @tsv' | sort -k1,1 -k3,3nr | awk '!seen[$1]++'
```

## 5. 무중단 판정

**"무중단"은 아래 1·2를 모두 만족하는 것**으로 정한다 (Phase 2 완료 기준: "업그레이드하는 동안 k6 5xx 0건").

| # | 기준 | 어디서 보나 | 이유 |
|---|---|---|---|
| 1 | **5xx 0건** (`http_5xx count==0`) | k6 report | 사용자가 본 서버 오류. ALB가 만든 502/503/504와 앱 500을 모두 센다 |
| 2 | **연결 오류 0건** (`http_conn_errors count==0`, status 0) | k6 report | 응답조차 못 받은 실패(연결 거부·리셋·10초 타임아웃). 5xx만 세면 이게 빠진다 |
| 3 | 흐름 성공률 > 99% (`flow_success`) | k6 report | 200이지만 내용이 틀린 경우(예: 주문 폼 검증 실패) 보조 확인 |
| 4 | p95 지연 < `P95_MS` (성공 응답 기준) | k6 report | 기준선 p95의 2배 이내. 지연 증가는 "느려짐"이지 "중단"이 아니므로 **판정 실패가 아니라 기록 대상**이다 |
| 5 | 4xx 포함 실패율 < 1% (`http_req_failed`) | k6 report | 보조 |

**함께 볼 지표** (k6만으로는 원인을 모른다):

| 지표 | 출처 | 해석 |
|---|---|---|
| `HTTPCode_ELB_5XX_Count` (+ `_502_`, `_503_`, `_504_`) | CloudWatch `AWS/ApplicationELB`, 차원 `LoadBalancer` | **ALB가 만든** 오류. 502 = 타깃이 연결을 끊음/거부(파드 종료 경쟁), 503 = 건강한 타깃 없음, 504 = 타깃 응답 시간 초과 |
| `HTTPCode_Target_5XX_Count` | 같은 네임스페이스, 차원 `TargetGroup`,`LoadBalancer` | **ui 앱이 돌려준** 5xx (대개 백엔드 호출 실패가 ui에서 500으로 나옴) |
| `TargetConnectionErrorCount` | 같음 | ALB가 타깃에 연결하지 못한 횟수 (종료 중인 파드로 보낸 요청) |
| `HealthyHostCount` / `UnHealthyHostCount` | 차원 `TargetGroup` | ui 타깃이 1개 이하로 떨어진 순간이 있는지 |
| `TargetResponseTime` | 차원 `LoadBalancer` | **초 단위** (k6는 ms) |
| Prometheus `http_server_requests_seconds_count{status=~"5.."}` | Grafana (kube-prometheus-stack) | ui/carts/orders(Spring Boot) 서비스별 5xx. 어느 백엔드가 원인인지 |
| `kube_pod_container_status_restarts_total`, `kube_deployment_status_replicas_available` | Prometheus | 재시작, 가용 replica가 1 아래로 떨어졌는지 |

CloudWatch 조회 예 (1분 단위 합계, 측정 시간대로 바꾼다):

```bash
LB=$(aws elbv2 describe-load-balancers --region ap-northeast-2 \
  --query "LoadBalancers[?starts_with(LoadBalancerName,'k8s-retail')].LoadBalancerArn | [0]" --output text | sed 's#.*:loadbalancer/##')
for m in HTTPCode_ELB_5XX_Count HTTPCode_Target_5XX_Count TargetConnectionErrorCount; do
  echo "== $m"
  aws cloudwatch get-metric-statistics --region ap-northeast-2 --namespace AWS/ApplicationELB \
    --metric-name "$m" --dimensions Name=LoadBalancer,Value="$LB" \
    --start-time 2026-12-30T01:00:00Z --end-time 2026-12-30T03:00:00Z --period 60 --statistics Sum \
    --query 'sort_by(Datapoints,&Timestamp)[?Sum>`0`].[Timestamp,Sum]' --output text
done
```

> CloudWatch 지표는 데이터가 없으면(오류 0) 점이 아예 없다. 빈 출력 = 0건이다.
> Prometheus는 drain 중 자기 파드도 옮겨지므로 1~2분 빈 구간이 생길 수 있다. **판정은 클러스터 밖에서 재는 k6가 기준**이다.

## 6. Spot 회수와 구분하기

Spot 노드라 측정 중 회수(또는 리밸런스 권고에 따른 교체)가 섞일 수 있다 (ADR-005). 오류 시각이 **내가 drain한 시각(`events.log`)과 맞지 않으면** 아래를 본다. 명령은 [런북 §9](../docs/runbooks/eks-upgrade.md#9-spot-회수와-구분하기)에 있다.
