# loadtest

k6 스크립트 (Phase 2). 클러스터 업그레이드와 배포 중에 계속 부하를 걸어 5xx 발생 여부와 지연 시간을 측정한다.
- `scenario.js`: 홈 → 상품 목록 → 장바구니 → 주문 흐름
- 결과는 `results/` (gitignore)
