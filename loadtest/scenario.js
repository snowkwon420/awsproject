// Phase 2 무중단 측정용 k6 시나리오 (k6 2.4.0에서 검증)
// ui(ALB)를 통한 사용자 흐름을 반복한다: 홈 → 상품 목록 → 상품 상세 → 장바구니 담기 → 체크아웃(배송지 → 배송 방법 → 결제) → 주문 완료
// 경로와 폼 필드는 upstream retail-store-sample-app v1.6.3 ui 소스에서 확인했다
//   CartController(POST /cart: productId, quantity), CheckoutController(POST /checkout, /checkout/delivery, /checkout/payment),
//   payload/*Request.java(필드 이름·검증 규칙), templates/order.html("Order ID"), SessionIDWebFilter(쿠키 SESSIONID)
//
// 실행: loadtest/run.sh 참고 (README). 필수 환경 변수 BASE_URL=http://<ALB DNS>
// 판정 기준(무중단)은 아래 thresholds와 loadtest/README.md "무중단 판정"에 있다

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';
import exec from 'k6/execution';

// ---------- 설정 (환경 변수, -e KEY=VALUE) ----------
const BASE_URL = (__ENV.BASE_URL || '').replace(/\/+$/, '');
const MODE = __ENV.MODE || 'soak'; // soak: 업그레이드 동안 지속 / smoke: 1 VU 1회 (문법·흐름 확인)
const VUS = parseInt(__ENV.VUS || '5', 10);
const DURATION = __ENV.DURATION || '90m';
const THINK = parseFloat(__ENV.THINK || '1'); // 단계 사이 쉬는 시간(초). 사람처럼 천천히 → 낮은 부하
const P95_MS = parseInt(__ENV.P95_MS || '1000', 10); // 리허설 기준선을 보고 조정한다 (README)
const RUN_ID = __ENV.RUN_ID || 'adhoc';
const RESULTS_DIR = __ENV.RESULTS_DIR || 'results';

// upstream load-generator(helpers.js)의 상품 ID. /catalog 파싱에 실패할 때만 쓴다
const FALLBACK_PRODUCT_IDS = [
  'cc789f85-1476-452a-8100-9e74502198e0',
  '87e89b11-d319-446d-b9be-50adcca5224a',
  '4f18544b-70a5-4352-8e19-0d070f46745d',
  '79bce3f3-935f-4912-8c62-0d2f3e059405',
  'd27cf49f-b689-4a75-a249-d373e0330bb5',
  '1ca35e86-4b4c-4124-b6b5-076ba4134d0d',
  '631a3db5-ac07-492c-a994-8cd56923c112',
  '8757729a-c518-4356-8694-9e795a9b3237',
  'd4edfedb-dbe9-4dd9-aae8-009489394955',
];

// ---------- 지표 ----------
// 무중단 판정의 핵심. 단계(step) 태그로 어디서 났는지 본다
const http5xx = new Counter('http_5xx');
// 응답 자체가 없는 실패(status 0: 연결 거부·리셋·타임아웃). ALB 앞단 문제나 IP 허용 목록(inbound-cidrs) 문제도 여기로 온다
const connErrors = new Counter('http_conn_errors');
const ordersCompleted = new Counter('orders_completed');
// 한 바퀴(홈~주문)가 끝까지 성공했는지
const flowSuccess = new Rate('flow_success');
const flowDuration = new Trend('flow_duration', true);
// 단계별 실패(상태 코드·내용 검사 실패). 바퀴를 멈춘 지점이 여기 step 태그로 남는다
const stepFailures = new Counter('step_failures');

const scenarios = {
  soak: {
    executor: 'constant-vus',
    vus: VUS,
    duration: DURATION,
    gracefulStop: '30s',
  },
  smoke: {
    executor: 'per-vu-iterations',
    vus: 1,
    iterations: 1,
    maxDuration: '2m',
  },
};

if (!scenarios[MODE]) {
  throw new Error(`MODE는 soak 또는 smoke: ${MODE}`);
}

export const options = {
  scenarios: { [MODE]: scenarios[MODE] },
  thresholds: {
    // 무중단 판정 (README): 5xx 0건, 연결 오류 0건
    http_5xx: ['count==0'],
    http_conn_errors: ['count==0'],
    // 보조: 4xx까지 포함한 실패율, 흐름 성공률, 지연
    http_req_failed: ['rate<0.01'],
    flow_success: ['rate>0.99'],
    'http_req_duration{expected_response:true}': [`p(95)<${P95_MS}`],
  },
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
  userAgent: 'awsproject-k6-phase2',
  // ALB는 노드(IP)가 바뀔 수 있다(스케일, 유지보수). k6 기본 DNS 캐시를 1분으로 두고 IP를 돌아가며 쓴다 (README §2)
  dns: { ttl: '1m', select: 'roundRobin', policy: 'preferIPv4' },
  // k6는 HTML 안의 정적 자원(css/js/이미지)을 받지 않는다 → ui 페이지 요청만 측정한다
};

// 한 요청이 매달려도 흐름이 멈추지 않게 10초에서 끊고 status 0(타임아웃)으로 센다
// (k6 기본 60초면 drain 중 매달린 연결 하나가 VU 하나를 1분 동안 묶는다)
const REQ_TIMEOUT = '10s';

export function setup() {
  if (!BASE_URL) {
    throw new Error('BASE_URL이 필요하다: -e BASE_URL=http://<ALB DNS>');
  }
  return { startedAt: new Date().toISOString() };
}

// 모든 요청을 이 함수로 보낸다: 5xx·연결 오류를 단계 태그와 함께 세고, 시각을 로그로 남긴다 (drain 이벤트와 맞춰 보기 위해)
function req(step, method, path, body) {
  const params = {
    tags: { step, name: step },
    timeout: REQ_TIMEOUT,
    redirects: 5,
  };
  const url = `${BASE_URL}${path}`;
  const res = method === 'GET' ? http.get(url, params) : http.post(url, body, params);

  if (res.status === 0) {
    connErrors.add(1, { step });
    logFailure(step, res);
  } else if (res.status >= 500) {
    http5xx.add(1, { step, status: String(res.status) });
    logFailure(step, res);
  }
  return res;
}

function logFailure(step, res) {
  // 한 줄 JSON → run.sh가 콘솔 로그 파일로 남긴다. ALB 응답의 server 헤더로 ALB가 만든 에러(awselb)인지 앱 에러인지 구분한다
  console.warn(
    JSON.stringify({
      t: new Date().toISOString(),
      vu: exec.vu.idInTest,
      iter: exec.vu.iterationInScenario,
      step,
      status: res.status,
      error: res.error || '',
      error_code: res.error_code || 0,
      server: (res.headers && (res.headers.Server || res.headers.server)) || '',
    }),
  );
}

function ok(res, step, extra) {
  const checks = {};
  checks[`${step}: 200`] = (r) => r.status === 200;
  if (extra) {
    checks[`${step}: ${extra.name}`] = (r) => extra.fn(r);
  }
  return check(res, checks);
}

function pickProductId(catalogBody) {
  const ids = [];
  const re = /\/catalog\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})/g;
  let m;
  while ((m = re.exec(catalogBody || '')) !== null) {
    if (ids.indexOf(m[1]) < 0) ids.push(m[1]);
  }
  const pool = ids.length > 0 ? ids : FALLBACK_PRODUCT_IDS;
  return pool[Math.floor(Math.random() * pool.length)];
}

function pickDeliveryToken(body) {
  // checkout-delivery.html: <input type="radio" th:field="*{token}" ... th:value="${option.token}">
  const inputs = (body || '').match(/<input[^>]*type="radio"[^>]*>/g) || [];
  for (const tag of inputs) {
    const v = tag.match(/value="([A-Za-z0-9-]+)"/);
    if (v) return v[1];
  }
  return 'priority-mail'; // MockShippingService의 첫 옵션 (upstream load-generator와 같은 값)
}

export default function () {
  // k6는 반복(iteration)마다 쿠키 jar를 비운다 → 매 바퀴가 새 SESSIONID(새 장바구니)로 시작한다
  // 한 단계가 실패하면 그 바퀴를 바로 멈춘다: 장바구니 담기가 실패했는데 체크아웃을 계속하면
  // 원래 오류 1건이 뒤 단계의 4xx/5xx로 불어나서 "몇 건이 났나"가 부풀려진다
  const t0 = Date.now();
  const finish = (success) => {
    flowSuccess.add(success);
    flowDuration.add(Date.now() - t0);
    sleep(THINK);
  };
  // 단계 하나: 요청 → 판정. 실패하면 step 태그로 step_failures를 센다
  const step = (name, method, path, body, extra) => {
    const res = req(name, method, path, body);
    const passed = ok(res, name, extra);
    if (!passed) stepFailures.add(1, { step: name });
    return { res, passed };
  };

  const home = step('home', 'GET', '/');
  if (!home.passed) return finish(false);
  sleep(THINK);

  const list = step('catalog', 'GET', '/catalog');
  if (!list.passed) return finish(false);
  sleep(THINK);

  const productId = pickProductId(list.res.body);
  const detail = step('product', 'GET', `/catalog/${productId}`, null, {
    name: 'add-to-cart form',
    fn: (r) => (r.body || '').indexOf('name="productId"') >= 0,
  });
  if (!detail.passed) return finish(false);
  sleep(THINK);

  // POST /cart → redirect:/cart (k6가 따라간다)
  const cart = step('cart_add', 'POST', '/cart', { productId, quantity: '1' }, {
    name: 'redirected to /cart',
    fn: (r) => /\/cart(\?|$)/.test(r.url),
  });
  if (!cart.passed) return finish(false);
  sleep(THINK);

  const checkout = step('checkout', 'GET', '/checkout');
  if (!checkout.passed) return finish(false);
  sleep(THINK);

  // ShippingAddressRequest: firstName, lastName, email, address1, address2, city, state([A-Z]{2}), zipCode([0-9]{5})
  const shipping = step('checkout_shipping', 'POST', '/checkout', {
    firstName: 'John',
    lastName: 'Doe',
    email: 'john_doe@example.com',
    address1: '100 Main Street',
    address2: '',
    city: 'Anytown',
    state: 'CA',
    zipCode: '11111',
  }, { name: 'delivery page', fn: (r) => (r.body || '').indexOf('/checkout/delivery') >= 0 });
  if (!shipping.passed) return finish(false);
  sleep(THINK);

  const delivery = step('checkout_delivery', 'POST', '/checkout/delivery', { token: pickDeliveryToken(shipping.res.body) }, {
    name: 'payment page',
    fn: (r) => (r.body || '').indexOf('/checkout/payment') >= 0,
  });
  if (!delivery.passed) return finish(false);
  sleep(THINK);

  // PaymentDetailsRequest: cardHolder, cardNumber(16자리), expiryDate(MM/YY), cvc(3자리)
  const order = step('checkout_payment', 'POST', '/checkout/payment', {
    cardHolder: 'John Doe',
    cardNumber: '1234567890123456',
    expiryDate: '01/35',
    cvc: '123',
  }, { name: 'order placed', fn: (r) => (r.body || '').indexOf('Order ID') >= 0 });
  if (order.passed) ordersCompleted.add(1);
  return finish(order.passed);
}

// ---------- 결과 저장 ----------
// results/<RUN_ID>-summary.json: k6 요약 데이터 전체 (재분석용)
// results/<RUN_ID>-report.md: 사람이 읽는 판정표 (작업 일지에 붙인다)
function metricValue(data, name, key) {
  const m = data.metrics[name];
  if (!m || !m.values) return 0;
  return m.values[key] === undefined ? 0 : m.values[key];
}

function thresholdLines(data) {
  const lines = [];
  for (const name of Object.keys(data.metrics).sort()) {
    const th = data.metrics[name].thresholds;
    if (!th) continue;
    for (const expr of Object.keys(th)) {
      lines.push(`| \`${name}\` | \`${expr}\` | ${th[expr].ok ? 'PASS' : '**FAIL**'} |`);
    }
  }
  return lines;
}

function fmt(n, digits) {
  return Number(n || 0).toFixed(digits === undefined ? 1 : digits);
}

export function handleSummary(data) {
  const reqs = metricValue(data, 'http_reqs', 'count');
  const n5xx = metricValue(data, 'http_5xx', 'count');
  const nConn = metricValue(data, 'http_conn_errors', 'count');
  const orders = metricValue(data, 'orders_completed', 'count');
  const verdict = n5xx === 0 && nConn === 0 ? 'PASS (무중단)' : 'FAIL';
  const durMin = (data.state && data.state.testRunDurationMs ? data.state.testRunDurationMs : 0) / 60000;

  const md = [
    `# k6 결과 ${RUN_ID}`,
    '',
    `- 대상: ${BASE_URL || '(BASE_URL 없음)'}`,
    `- 모드: ${MODE}, VU ${MODE === 'smoke' ? 1 : VUS}, 실행 ${fmt(durMin)}분, 끝난 시각 ${new Date().toISOString()}`,
    `- **판정: ${verdict}** (5xx ${n5xx}건, 연결 오류 ${nConn}건)`,
    '',
    '| 지표 | 값 |',
    '|---|---|',
    `| 요청 수 | ${reqs} (${fmt(metricValue(data, 'http_reqs', 'rate'), 2)} req/s) |`,
    `| 5xx | ${n5xx} |`,
    `| 연결 오류 (status 0) | ${nConn} |`,
    `| 실패율 (http_req_failed, 4xx 포함) | ${fmt(metricValue(data, 'http_req_failed', 'rate') * 100, 3)}% |`,
    `| 흐름 성공률 | ${fmt(metricValue(data, 'flow_success', 'rate') * 100, 2)}% |`,
    `| 단계 실패 (바퀴 중단 지점, 단계별은 raw의 step 태그) | ${metricValue(data, 'step_failures', 'count')} |`,
    `| 완료 주문 | ${orders} |`,
    `| 지연 p50 / p95 / p99 (ms, 성공 응답) | ${fmt(metricValue(data, 'http_req_duration{expected_response:true}', 'med'))} / ${fmt(metricValue(data, 'http_req_duration{expected_response:true}', 'p(95)'))} / ${fmt(metricValue(data, 'http_req_duration{expected_response:true}', 'p(99)'))} |`,
    `| 지연 max (ms) | ${fmt(metricValue(data, 'http_req_duration', 'max'))} |`,
    '',
    '| 지표 | threshold | 결과 |',
    '|---|---|---|',
    ...thresholdLines(data),
    '',
    '5xx·연결 오류의 시각과 단계는 `results/<RUN_ID>-console.log`의 JSON 줄(`"status":5xx`)에서 본다.',
    '',
  ].join('\n');

  const out = {};
  out[`${RESULTS_DIR}/${RUN_ID}-summary.json`] = JSON.stringify(data, null, 2);
  out[`${RESULTS_DIR}/${RUN_ID}-report.md`] = md;
  out.stdout = `\n${md}\n`;
  return out;
}
