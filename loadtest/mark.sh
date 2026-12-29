#!/usr/bin/env bash
# 업그레이드 단계 시각을 k6 결과와 같은 RUN_ID 파일에 남긴다 (UTC). k6 콘솔 로그의 5xx 시각과 맞춰 본다
# 사용법: loadtest/mark.sh <RUN_ID> "blue drain 시작: ip-10-0-16-12"
set -euo pipefail
cd "$(dirname "$0")"
RUN_ID="${1:?RUN_ID (run.sh가 처음에 출력)}"
shift
mkdir -p results
line="$(date -u +%FT%TZ) $*"
echo "${line}" >> "results/${RUN_ID}-events.log"
echo "${line}"
