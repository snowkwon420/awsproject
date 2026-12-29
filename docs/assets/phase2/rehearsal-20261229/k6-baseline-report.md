# k6 결과 20261229-223413-baseline

- 대상: http://k8s-retail-92c63e4394-1328243446.ap-northeast-2.elb.amazonaws.com
- 모드: soak, VU 5, 실행 10.1분, 끝난 시각 2026-12-29T13:44:20.859Z
- **판정: PASS (무중단)** (5xx 0건, 연결 오류 0건)

| 지표 | 값 |
|---|---|
| 요청 수 | 3195 (5.26 req/s) |
| 5xx | 0 |
| 연결 오류 (status 0) | 0 |
| 실패율 (http_req_failed, 4xx 포함) | 0.000% |
| 흐름 성공률 | 100.00% |
| 단계 실패 (바퀴 중단 지점, 단계별은 raw의 step 태그) | 0 |
| 완료 주문 | 355 |
| 지연 p50 / p95 / p99 (ms, 성공 응답) | 47.6 / 140.4 / 239.5 |
| 지연 max (ms) | 1995.9 |

| 지표 | threshold | 결과 |
|---|---|---|
| `flow_success` | `rate>0.99` | PASS |
| `http_5xx` | `count==0` | PASS |
| `http_conn_errors` | `count==0` | PASS |
| `http_req_duration{expected_response:true}` | `p(95)<1000` | PASS |
| `http_req_failed` | `rate<0.01` | PASS |

5xx·연결 오류의 시각과 단계는 `results/<RUN_ID>-console.log`의 JSON 줄(`"status":5xx`)에서 본다.
