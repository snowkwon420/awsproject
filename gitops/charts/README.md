# gitops/charts — upstream 차트 fork

[aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app)의 서비스 차트 1.6.3을 가져와 **무중단에 필요한 값만** values로 받게 고쳤다 ([TS-007](../../docs/troubleshooting/TS-007-chart-no-prestop.md), Phase 2 리허설에서 파드 종료 순간 5xx 41건).

| 원본 | `oci://public.ecr.aws/aws-containers/retail-store-sample-<svc>-chart:1.6.3` |
|---|---|
| 버전 표기 | `Chart.yaml`의 version은 **1.6.3 그대로** 둔다. 이미지 태그 기본값이 `.Chart.Version`이라 바꾸면 없는 이미지 태그(`1.6.3-awsproject.1`)를 받으려 한다 |
| 바꾼 것 | `templates/deployment.yaml`: `strategy`, `terminationGracePeriodSeconds`, 컨테이너 `lifecycle`을 values로 / `values.yaml`: 같은 키 추가 (**기본값은 upstream 동작과 같다**) |
| 바꾼 위치 표시 | 주석 `[awsproject patch]` |

- 원본 그대로인 커밋 → 패치 커밋 순서라 `git log -p -- gitops/charts`로 diff만 볼 수 있다
- 실제 값(preStop 15초 등)은 차트가 아니라 `gitops/apps/values/common.yaml`에서 준다
- `strategy.type: Recreate`로 바꿀 때는 `rollingUpdate: null`도 함께 준다 (차트 기본 `rollingUpdate`가 병합되어 API가 거부한다, TS-004와 같은 함정)
- 버전 고정: OCI 태그 대신 **이 레포의 git 커밋**이 차트 버전이다 (ApplicationSet `targetRevision: main`, main은 PR로만 바뀐다)
- upstream을 올릴 때: 새 버전을 원본 그대로 덮어쓰고 커밋 → `[awsproject patch]` 부분을 다시 적용
