#!/usr/bin/env bash
# k6 실행 래퍼: 결과 파일 이름을 RUN_ID로 맞추고, 콘솔 로그(5xx 시각)와 원본 시계열을 results/에 남긴다
# 사용법:
#   BASE_URL=http://<ALB DNS> loadtest/run.sh <라벨>            # soak (기본 5 VU, 90분)
#   BASE_URL=... VUS=10 DURATION=60m loadtest/run.sh upgrade-1.37
#   BASE_URL=... MODE=smoke loadtest/run.sh smoke              # 1 VU 1회, 흐름 확인
# 끝나면 종료 코드: 0 = 모든 threshold 통과, 99 = threshold 실패(k6 규칙)
set -euo pipefail

cd "$(dirname "$0")"

: "${BASE_URL:?BASE_URL=http://<ALB DNS> 가 필요하다 (kubectl -n ui get ingress ui)}"
LABEL="${1:-run}"
MODE="${MODE:-soak}"
VUS="${VUS:-5}"
DURATION="${DURATION:-90m}"
P95_MS="${P95_MS:-1000}"
RUN_ID="$(date +%Y%m%d-%H%M%S)-${LABEL}"

mkdir -p results
echo "RUN_ID=${RUN_ID}  (이벤트 기록: loadtest/mark.sh ${RUN_ID} \"<무엇을 했나>\")"
echo "$(date -u +%FT%TZ) start mode=${MODE} vus=${VUS} duration=${DURATION} base_url=${BASE_URL}" >> "results/${RUN_ID}-events.log"

set +e
k6 run \
  -e BASE_URL="${BASE_URL}" -e MODE="${MODE}" -e VUS="${VUS}" -e DURATION="${DURATION}" \
  -e P95_MS="${P95_MS}" -e RUN_ID="${RUN_ID}" -e RESULTS_DIR=results \
  --out "json=results/${RUN_ID}-raw.json.gz" \
  scenario.js 2>&1 | tee "results/${RUN_ID}-console.log"
rc=${PIPESTATUS[0]}
set -e

echo "$(date -u +%FT%TZ) end rc=${rc}" >> "results/${RUN_ID}-events.log"
echo "결과: loadtest/results/${RUN_ID}-report.md (k6 종료 코드 ${rc})"
exit "${rc}"
