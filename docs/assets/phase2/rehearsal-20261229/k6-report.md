# k6 결과 20261229-225213-rehearsal-bg

- 대상: http://k8s-retail-92c63e4394-1328243446.ap-northeast-2.elb.amazonaws.com
- 모드: soak, VU 5, 실행 28.8분, 끝난 시각 2026-12-29T14:21:02.079Z
- **판정: FAIL** (5xx 29건, 연결 오류 12건)

| 지표 | 값 |
|---|---|
| 요청 수 | 8971 (5.19 req/s) |
| 5xx | 29 |
| 연결 오류 (status 0) | 12 |
| 실패율 (http_req_failed, 4xx 포함) | 0.457% |
| 흐름 성공률 | 95.98% |
| 단계 실패 (바퀴 중단 지점, 단계별은 raw의 step 태그) | 41 |
| 완료 주문 | 979 |
| 지연 p50 / p95 / p99 (ms, 성공 응답) | 45.8 / 133.8 / 242.0 |
| 지연 max (ms) | 10010.8 |

| 지표 | threshold | 결과 |
|---|---|---|
| `flow_success` | `rate>0.99` | **FAIL** |
| `http_5xx` | `count==0` | **FAIL** |
| `http_conn_errors` | `count==0` | **FAIL** |
| `http_req_duration{expected_response:true}` | `p(95)<300` | PASS |
| `http_req_failed` | `rate<0.01` | PASS |

5xx·연결 오류의 시각과 단계는 `results/<RUN_ID>-console.log`의 JSON 줄(`"status":5xx`)에서 본다.
