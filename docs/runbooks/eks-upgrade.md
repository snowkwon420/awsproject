---
title: "eks-upgrade"
type: runbook
phase: 2
status: draft
tags:
  - runbook
  - eks
  - upgrade
updated: 2026-12-29
---

# 런북 · EKS 무중단 업그레이드 (1.36 → 1.37, 노드 그룹 Blue/Green)

> 목표: k6로 ui에 계속 사용자 흐름을 보내는 동안 컨트롤 플레인 → 애드온 → 노드(Blue/Green 교체) 순서로 올리고, **k6 5xx 0건·연결 오류 0건**을 확인한다 (Phase 2 완료 기준).
> 관련: [00-roadmap](../00-roadmap.md) Phase 2 · [01-phase1-architecture](../01-phase1-architecture.md) §5·§6·§10 · [loadtest/README](../../loadtest/README.md) · ADR-005, ADR-008, ADR-015
> 근거 문서(2026-12-29 확인): EKS [Update cluster](https://docs.aws.amazon.com/eks/latest/userguide/update-cluster.html) · [Rollback](https://docs.aws.amazon.com/eks/latest/userguide/rollback-cluster.html) · [MNG update behavior](https://docs.aws.amazon.com/eks/latest/userguide/managed-node-update-behavior.html) · [Delete MNG](https://docs.aws.amazon.com/eks/latest/userguide/delete-managed-node-group.html) · [MNG Spot](https://docs.aws.amazon.com/eks/latest/userguide/managed-node-groups.html) · [Best Practices: Load balancing](https://docs.aws.amazon.com/eks/latest/best-practices/load-balancing.html) · [LBC pod readiness gate](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/deploy/pod_readiness_gate/) · [Kubernetes version skew](https://kubernetes.io/releases/version-skew-policy/)

**전제**
- 명령은 **사용자가 직접** 실행한다 (에이전트는 apply/drain을 하지 않는다, ADR-010).
- `make 20-eks`는 `-auto-approve`라서 이 런북에서는 쓰지 않는다. **항상 `terraform plan -out` → 눈으로 확인 → `terraform apply <plan>`** 순서로 한다.
- 레포 루트에서 시작한다. `AWS_PROFILE=awsproject`, `aws sso login`이 되어 있어야 한다 (세션 8시간).
- 터미널 3개: **A** = k6, **B** = 런북 명령, **C** = 관찰(`kubectl get pods -A -w` 등).

---

## 0. 무중단 설정 현황 (A단계 결과)

| 항목 | 현재 값 | 어디서 | 비고 |
|---|---|---|---|
| replicas / PDB / zone 분산 | 2 / `maxUnavailable: 1` / `topologySpreadConstraints` zone, ScheduleAnyway | `gitops/apps/values/common.yaml`, `<svc>.yaml` | Phase 1부터 |
| readiness probe | 차트 고정값 (ui·carts·orders `/actuator/health/readiness` initialDelay 10s, catalog·checkout `/health`) | 차트 1.6.3 | **values로 못 바꾼다** |
| liveness probe | 없음 | 차트 1.6.3 | **values로 못 넣는다** |
| `preStop` | **`sleep 15s`** (Kubernetes 내장 sleep 액션) | `gitops/apps/values/common.yaml` + fork 차트 `gitops/charts` | 2026-12-30 추가 (TS-007, ADR-016) |
| `terminationGracePeriodSeconds` | **45** | 같은 곳 | preStop 15 + Spring graceful 단계당 최대 30 |
| Deployment rollout 전략 | **`maxUnavailable: 0`, `maxSurge: 1`** (upstream 고정값은 1/25%) | 같은 곳 | 새 파드가 Ready(ui는 ALB Healthy)가 된 뒤에만 옛 파드를 내린다 |
| 앱 graceful shutdown | ui·carts·orders: Spring Boot `server.shutdown=graceful`(이미지의 `prod` 프로필), 단계당 최대 30초 / catalog(Go): SIGTERM → `srv.Shutdown` 5초 / checkout(Node): SIGTERM → OTel 종료 후 `process.exit(0)` | upstream v1.6.3 소스 | 설정 추가 불필요 (worklog 표 참고) |
| **LBC pod readiness gate** | ui 네임스페이스 라벨 `elbv2.k8s.aws/pod-readiness-gate-inject=enabled` | `gitops/apps/retail-appset.yaml` `managedNamespaceMetadata` | **Phase 2에서 추가**. 새 ui 파드는 ALB 타깃이 Healthy여야 Ready |
| ALB deregistration delay | **45초** (기본 300초) | `gitops/apps/values/ui.yaml` `target-group-attributes` | Phase 2에서 30 → 2026-12-30에 파드 최대 수명(grace 45)에 맞춰 45 |
| ALB 헬스 체크 | 10초 간격, 타임아웃 5초, healthy 2회, unhealthy 2회 (LBC 기본 15초 간격) | 같은 파일 | Phase 2에서 추가. 새 파드가 약 20초 만에 Healthy |

**시간 값의 관계** (근거: EKS Best Practices "Load balancing" — 파드 삭제 시 kubelet의 SIGTERM과 엔드포인트 제거가 **동시에** 시작되고, LBC가 ALB에서 타깃을 빼는 데 시간이 걸린다):

```
파드 삭제 ─┬─ kubelet: preStop sleep 15s (앱은 평소처럼 요청 처리) → SIGTERM → 진행 중 요청 마무리(≤30s) → 종료 / 45s에 SIGKILL
           └─ EndpointSlice terminating → LBC → DeregisterTargets(리허설 실측 약 2초) → ALB 타깃 draining(최대 45s) → 제거
              → preStop 15초 안에 ALB·kube-proxy가 새 요청을 끊으므로, SIGTERM 때는 새 요청이 오지 않는다
```

- deregistration delay(45초) = grace(45초): ALB가 draining으로 기다려 주는 시간을 파드 최대 수명에 맞춘다. 기본 300초는 이미 죽은 타깃을 5분간 목록에 남긴다.
- Spot 회수 통지는 2분이다. grace 45초(preStop 포함)는 그 안에 끝난다.
- ~~**제약**: preStop이 없어서 종료 경쟁을 막을 수 없다~~ → **해결 (2026-12-30)**: C단계 리허설에서 오류 41건이 모두 파드 종료 1~3초 안에 나서(TS-007) 차트를 fork하고 위 값을 넣었다 (ADR-016). 리허설 재측정으로 확인한다.
- 남을 수 있는 경쟁: 백엔드가 SIGTERM에 유휴 keep-alive 연결을 바로 닫으면(catalog Go `srv.Shutdown`, checkout Node `process.exit`) 그 연결을 다시 쓰던 ui 요청이 500이 될 수 있다. 재측정에서 백엔드 종료 시각의 500을 따로 센다.

---

## 1. 준비 (클러스터 기동 직후, 약 5분)

```bash
make up-timed                    # 약 28분 (Phase 1 측정)
aws eks update-kubeconfig --name retail-eks --region ap-northeast-2
```

**ui 파드는 재구축 직후 항상 한 번 다시 띄운다** (1-2 → 1-4, 생략하지 않는 단계).
이유: LBC webhook은 파드를 **만들 때** "그 파드를 고르는 Service를 가리키는 TargetGroupBinding(TGB)이 있는가"를 보고 gate를 넣는다. ArgoCD는 Deployment와 Ingress를 같은 sync에서 적용하므로, 첫 ui 파드는 LBC가 Ingress → ALB → TGB를 만들기 **전에** 생긴다 → 라벨이 있어도 gate가 빠진다. (근본 해결 = Ingress를 Deployment보다 앞선 sync-wave로. 이제 fork 차트(ADR-016)가 있어 가능하지만 Service도 함께 앞 wave여야 LBC가 TGB를 만든다 — 후속 과제)

| # | 확인 | 명령 | 기대 |
|---|---|---|---|
| 1-1 | ui 네임스페이스 라벨 | `kubectl get ns ui --show-labels` | `elbv2.k8s.aws/pod-readiness-gate-inject=enabled` (다른 4개는 `disabled`) |
| 1-2 | TGB가 생겼는지 | `kubectl -n ui get targetgroupbindings` | 1개 (`ui` Service를 가리킴). 없으면 ALB가 아직이다 → `make wait-ready`가 끝났는지 확인 |
| 1-3 | ui 다시 띄우기 | `kubectl -n ui rollout restart deploy/ui && kubectl -n ui rollout status deploy/ui --timeout=5m` | 새 파드 2개 Ready. `maxUnavailable: 0`이라 도중에도 ui가 2개 아래로 내려가지 않는다 |
| 1-4 | ui 파드에 readiness gate | `kubectl -n ui get pods -o wide` | `READINESS GATES` 열이 `1/1` |
| 1-4b | preStop·grace가 들어갔는지 | `kubectl -n ui get deploy ui -o jsonpath='{.spec.template.spec.terminationGracePeriodSeconds} {.spec.template.spec.containers[0].lifecycle} {.spec.strategy.rollingUpdate}'` | `45 {"preStop":{"sleep":{"seconds":15}}} {"maxSurge":1,"maxUnavailable":0}` |
| 1-5 | ALB 타깃 그룹 속성 | 아래 명령 | `deregistration_delay.timeout_seconds = 30`, 헬스 체크 10초 |

```bash
TG=$(kubectl -n ui get targetgroupbindings -o jsonpath='{.items[0].spec.targetGroupARN}')
aws elbv2 describe-target-group-attributes --target-group-arn "$TG" \
  --query "Attributes[?Key=='deregistration_delay.timeout_seconds']"
aws elbv2 describe-target-groups --target-group-arns "$TG" \
  --query 'TargetGroups[0].[HealthCheckIntervalSeconds,HealthCheckTimeoutSeconds,HealthyThresholdCount,UnhealthyThresholdCount]'
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
```

**실패 시**
- 1-3 뒤에도 1-4가 `<none>`: ① 1-1 라벨 ② 1-2 TGB ③ LBC 파드가 Running인지(`kubectl -n kube-system get pods -l app.kubernetes.io/name=aws-load-balancer-controller`)를 차례로 보고 1-3을 다시 한다.
- 1-1에 라벨이 없음: ArgoCD가 예전 커밋을 보고 있다. `kubectl -n argocd get applicationset retail -o yaml | grep -A3 managedNamespaceMetadata`, ApplicationSet `status.conditions` 확인 (TS-005).
- LBC webhook은 `failurePolicy: Ignore`(차트 3.8.0 기본)라서 **LBC가 죽어 있을 때 만들어진 ui 파드에도 gate가 빠진다**. drain 중 LBC가 옮겨지는 순간과 겹칠 수 있으므로 §7에서 매번 1-4를 다시 본다.

---

## 2. 사전 점검 (약 15분, 결과를 작업 일지에 붙인다)

### 2-1. 버전
```bash
aws eks describe-cluster --name retail-eks --region ap-northeast-2 \
  --query 'cluster.{version:version,platform:platformVersion,status:status,upgradePolicy:upgradePolicy}'
kubectl get nodes -L node-group,eks.amazonaws.com/capacityType,topology.kubernetes.io/zone,node.kubernetes.io/instance-type
kubectl version            # 클라이언트는 1.36~1.38이면 된다 (컨트롤 플레인 ±1)
aws eks describe-cluster-versions --region ap-northeast-2 \
  --query 'clusterVersions[].[clusterVersion,status,endOfStandardSupportDate]' --output text
```
기대: 클러스터 1.36, 노드 3대 모두 kubelet 1.36(= 컨트롤 플레인과 같음, AWS 권장 전제), 1.37이 `STANDARD_SUPPORT`.

### 2-2. EKS Upgrade Insights (사용 중단 API 포함)
```bash
aws eks start-insights-refresh --cluster-name retail-eks --region ap-northeast-2   # 새 클러스터라 한 번 갱신
aws eks list-insights --cluster-name retail-eks --region ap-northeast-2 \
  --filter '{"categories":["UPGRADE_READINESS"]}' \
  --query 'insights[].[name,insightStatus.status,kubernetesVersion,lastRefreshTime]' --output table
# ERROR/WARNING이 있으면 하나씩
aws eks describe-insight --cluster-name retail-eks --region ap-northeast-2 --id <insight-id>
```
- 사용 중단 API는 insight가 **최근 30일 요청**을 보고 판단한다. 이 클러스터는 매번 새로 만들어서 기록이 짧다 → 직접 확인을 함께 한다:
```bash
kubectl get --raw /metrics | grep apiserver_requested_deprecated_apis
```
출력이 없으면 이번 기동 이후 사용 중단 API 호출 없음. 있으면 `group/version/resource`를 보고 어느 차트가 쓰는지 찾는다 ([Deprecated API Migration Guide](https://kubernetes.io/docs/reference/using-api/deprecation-guide/)).

**실패 시**: ERROR insight가 있으면 멈춘다. EKS는 insight 강제(`--force` 필요)를 일시적으로 되돌린 상태지만(2026-12 문서), Terraform으로 올리기 전에 원인을 해결하고 기록한다.

### 2-3. 애드온 호환 버전 (현재 → 1.37 기본값)
```bash
for a in vpc-cni coredns kube-proxy eks-pod-identity-agent aws-ebs-csi-driver metrics-server; do
  cur=$(aws eks describe-addon --cluster-name retail-eks --addon-name $a --region ap-northeast-2 --query addon.addonVersion --output text)
  def=$(aws eks describe-addon-versions --kubernetes-version 1.37 --addon-name $a --region ap-northeast-2 \
    --query 'addons[0].addonVersions[?compatibilities[?defaultVersion==`true`]].addonVersion | [0]' --output text)
  echo "$a  현재=$cur  1.37기본=$def"
done | tee /tmp/addon-versions-before.txt
```
- **이 출력을 작업 일지에 붙인다** (애드온 롤백할 때 "이전 버전"이 필요하다, §11).
- 20-eks는 `most_recent = false`라 Terraform이 `cluster_version`의 **기본 버전**을 쓴다 → §5 plan에 나오는 버전이 위 `1.37기본`과 같아야 한다.
- **`1.37기본`이 `None`인 애드온이 하나라도 있으면 멈춘다.** 1.37에 기본 버전이 지정되지 않은 것이라 Terraform 데이터 소스가 버전을 못 고른다 → 20-eks에서 그 애드온의 `addon_version`을 고정해야 한다 (infra-core 변경, 메인에 보고).

### 2-4. 클러스터 밖 컴포넌트 호환
| 컴포넌트 | 버전 | 확인 |
|---|---|---|
| AWS LBC | 차트 3.8.0 (v3.8.0) | 공식 문서의 지원 Kubernetes 최소 버전만 명시(1.22+). 1.37 상한 표기는 없음 → §4 후 LBC 로그에 에러가 없는지 본다 |
| ArgoCD | v3.6.7 | [ArgoCD 호환 표](https://argo-cd.readthedocs.io/en/stable/operator-manual/installation/#supported-versions)에서 1.37 지원 확인 |
| ESO, Argo Rollouts, kube-prometheus-stack | gitops/platform의 고정 버전 | 각 릴리스 노트에서 1.37 지원 확인. 불확실하면 기록하고 진행(§10에서 로그 확인) |

### 2-5. drain을 막는 PDB가 없는지
```bash
kubectl get pdb -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,MIN:.spec.minAvailable,MAX:.spec.maxUnavailable,ALLOWED:.status.disruptionsAllowed
```
기대: **`ALLOWED=0`인 PDB가 없을 것.** 앱 5개(`MAX=1`) 말고도 LBC(`MAX=1`, 2026-12-29 추가)·coredns·ebs-csi-controller 등 애드온 PDB가 함께 나온다. **`ALLOWED=0`인 PDB가 하나라도 있으면** 그 파드가 있는 노드의 drain이 끝나지 않는다 (MNG도 15분 뒤 `PodEvictionFailure`). 원인(파드가 이미 1개 NotReady 등)을 먼저 해결한다.

### 2-6. 배치 확인 (단일 장애점)
```bash
kubectl get pods -A --field-selector=status.phase=Running --sort-by=.spec.nodeName \
  -o custom-columns=NS:.metadata.namespace,POD:.metadata.name,NODE:.spec.nodeName
kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide      # CoreDNS 2개가 다른 노드인지
kubectl -n kube-system get pods -l app.kubernetes.io/name=aws-load-balancer-controller -o wide
kubectl -n monitoring get pvc -o wide; kubectl get pv -L topology.kubernetes.io/zone
```
- 앱 서비스마다 두 파드가 **다른 노드**에 있어야 한다 (같은 노드면 그 노드 drain 때 PDB가 하나씩 빼 주지만 시간이 늘어난다).
- **LBC는 replica 2, PDB `maxUnavailable: 1`**(2026-12-29 추가). 두 개가 동시에 내려가지는 않지만, drain 중 LBC 리더가 옮겨지면 몇 초간 타깃 등록·해제가 늦어진다 → ui 파드와 LBC 리더가 같은 노드면 그 노드는 **맨 마지막에** drain한다 (리더: `kubectl -n kube-system get lease aws-load-balancer-controller-leader -o jsonpath='{.spec.holderIdentity}'`).
- Prometheus PV(gp3)는 한 AZ에 묶여 있다 → green에 같은 AZ 노드가 있어야 Prometheus가 다시 뜬다.

### 2-6b. 노드 여유 자원 (rollout surge용)
`maxUnavailable: 0` / `maxSurge: 1`이라 배포(`rollout restart`, ArgoCD sync로 values가 바뀔 때)마다 서비스당 파드 1개가 **먼저 더** 떠야 한다. 오토스케일러가 없어 자리가 없으면 surge 파드가 Pending이 되고 롤아웃이 멈춘다 (옛 파드는 계속 서비스하므로 장애는 아니지만 600초 뒤 ArgoCD가 Degraded로 표시).
```bash
kubectl describe nodes | grep -A8 "Allocated resources" | grep -E "Name:|cpu|memory"
kubectl get nodes -L node.kubernetes.io/instance-type    # m6g.medium(1 vCPU)이 섞이면 빠듯하다
```
- 기대: 노드 하나 이상에 **CPU 150m, 메모리 512Mi** 이상 여유 (가장 큰 서비스 1개분). 서비스 5개를 동시에 롤링하면(차트 values 변경 직후) 합계 CPU 550m, 메모리 약 2Gi가 필요하다
- 실패 시: surge 파드 `describe`에 `Insufficient cpu/memory` → 일시적으로 노드 그룹 `desired_size`를 4로(사용자 apply), 또는 green이 떠 있는 동안 sync

### 2-7. 서브넷 여유 IP
```bash
aws ec2 describe-subnets --region ap-northeast-2 --filters Name=tag:kubernetes.io/role/internal-elb,Values=1 \
  --query 'Subnets[].[AvailabilityZone,CidrBlock,AvailableIpAddressCount]' --output table
```
컨트롤 플레인 업데이트에 최대 5개, green 노드 3대 + prefix delegation /28 몇 개가 필요하다. /20이라 충분해야 정상.

---

## 3. k6 시작 (기준선 10분 + 본 측정)

터미널 A:
```bash
export BASE_URL="http://$(kubectl -n ui get ingress ui -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
MODE=smoke loadtest/run.sh smoke                 # PASS, 주문 1건이어야 진행
DURATION=10m loadtest/run.sh baseline            # 기준선: p95를 기록 → P95_MS = 약 2배
DURATION=120m P95_MS=<기준선 p95 x2> loadtest/run.sh upgrade-1.37
```
- 처음 출력되는 `RUN_ID`를 터미널 B에서 쓴다: `export RUN_ID=<...>`
- 시작 후 **5분은 아무것도 하지 않는다** (업그레이드 전 구간 확보).
- 실패 시: smoke가 status 0이면 IP 허용 목록(`ui_inbound_cidrs`)과 노트북 공인 IP(`curl -s https://checkip.amazonaws.com`)를 비교한다.

---

## 4. 컨트롤 플레인 1.36 → 1.37 (예상 10~15분)

### 4-1. tfvars 바꾸기 (`terraform/20-eks/terraform.tfvars`, gitignore)
```hcl
cluster_version = "1.37"

# ⚠ 반드시 blue를 1.36으로 고정한다.
# main.tf: kubernetes_version = coalesce(ng.kubernetes_version, var.cluster_version)
# → blue = {} 그대로 두면 blue가 cluster_version을 따라가서 "제자리 롤링 업그레이드"가 plan에 들어간다 (Blue/Green이 아니게 됨)
node_groups = {
  blue = { kubernetes_version = "1.36" }
}
```

### 4-2. 컨트롤 플레인만 plan/apply
```bash
make init-20-eks
cd terraform/20-eks
terraform plan -target='module.eks.aws_eks_cluster.this[0]' -out=cp.tfplan
```
plan에서 확인할 것:
- `module.eks.aws_eks_cluster.this[0]` **update in-place**, `version: "1.36" -> "1.37"` **하나만**
- `must be replaced`(교체)가 있으면 **절대 apply하지 않는다** (클러스터 재생성 = 전면 중단)

```bash
../../loadtest/mark.sh "$RUN_ID" "CP 1.37 apply 시작"
terraform apply cp.tfplan
../../loadtest/mark.sh "$RUN_ID" "CP 1.37 apply 끝"
cd ../..
```
`-target`을 쓰는 이유: 20-eks의 애드온 버전은 `cluster_version`의 기본값을 읽기 때문에(`aws_eks_addon_version` 데이터 소스) 그냥 apply하면 애드온까지 한 번에 바뀐다. 단계별 시간과 영향을 따로 재려고 나눈다. (`-target`은 평소에 쓰지 않는 예외 기능이다. Terraform이 경고를 출력한다.)

### 4-3. 진행 관찰 (터미널 C)
```bash
aws eks list-updates --name retail-eks --region ap-northeast-2
aws eks describe-update --name retail-eks --region ap-northeast-2 --update-id <id> --query 'update.[type,status,errors]'
watch -n 30 "aws eks describe-cluster --name retail-eks --region ap-northeast-2 --query 'cluster.[version,status,platformVersion]' --output text"
```
- EKS는 새 API 서버를 띄워 교체한다. **시작하면 멈출 수 없다**. 검사에 실패하면 EKS가 되돌리고 1.36에 남는다 (앱은 영향 없음, AWS 문서).
- 업데이트 중 `kubectl`이 잠깐 끊길 수 있다 (API 서버 IP 교체). **앱 트래픽은 데이터 플레인이라 k6에 영향이 없어야 한다** → 여기서 5xx가 나면 기록하고 원인을 본다 (ArgoCD sync 재시도, LBC 재연결 등).

**확인**: `version=1.37`, `status=ACTIVE`, `kubectl version`의 Server 1.37, k6 5xx 0.
**실패 시**: `describe-update`의 `errors`를 그대로 작업 일지/TS에 남긴다. 1.36에 남아 있으면 원인 해결 후 4-2부터 다시.

---

## 5. 애드온 (예상 5~10분)

```bash
cd terraform/20-eks
terraform plan -out=addons.tfplan
```
plan에서 확인할 것 (cluster_version 1.37, blue 1.36 고정 상태). **허용 목록 밖의 변경이 하나라도 있으면 apply하지 않는다.**

| 허용 | 이유 |
|---|---|
| `module.eks.time_sleep.this[0]` **must be replaced** | 모듈 `node_groups.tf`의 `time_sleep` triggers에 `kubernetes_version = aws_eks_cluster.this[0].version`이 있다. §4에서 `-target`으로 클러스터만 올렸으므로 여기서 따라 바뀐다. 실제 리소스가 아니라 대기 타이머라 영향 없음 |
| `module.eks.aws_eks_addon.this["coredns"\|"kube-proxy"\|"aws-ebs-csi-driver"\|"metrics-server"]`, `module.eks.aws_eks_addon.before_compute["vpc-cni"\|"eks-pod-identity-agent"]` **update in-place** (`addon_version`) | §2-3의 `1.37기본`과 같은지 확인 |

| 반드시 0건 | |
|---|---|
| `module.eks.module.eks_managed_node_group["blue"]` 아래 변경 | blue가 제자리 교체되면 Blue/Green이 아니다 |
| 위 `time_sleep` 말고 `must be replaced`/`destroy` | 클러스터·IAM·access entry 교체는 전면 중단이 될 수 있다 |

- **blue 노드 그룹에 변경이 없어야 한다.** 20-eks는 `use_latest_ami_release_version = false`로 AMI를 생성 시점에 고정한다(2026-12-29 반영). 그래도 blue에 `release_version` 변경이 보이면 apply하지 말고 원인을 기록한다 (예: tfvars에 `ami_release_version`을 넣었는지).

```bash
../../loadtest/mark.sh "$RUN_ID" "addons apply 시작"
terraform apply addons.tfplan
../../loadtest/mark.sh "$RUN_ID" "addons apply 끝"
cd ../..
kubectl -n kube-system get ds,deploy
aws eks list-addons --cluster-name retail-eks --region ap-northeast-2
```
- vpc-cni(`aws-node`)·kube-proxy·pod-identity-agent는 DaemonSet 롤링, coredns는 Deployment 롤링(2개, PDB). 1.37 kube-proxy가 잠시 1.36 kubelet 위에서 도는 것은 Kubernetes skew 정책상 허용(kube-proxy는 kubelet보다 3 minor 이내 신·구 모두 가능, API 서버보다 새것만 금지).
- pod-identity-agent 재시작 중 carts·orders의 자격 증명 갱신이 실패할 수 있다(SDK가 캐시·재시도). 5xx가 나면 시각을 기록한다.

**확인**: 애드온 6개 `ACTIVE`, `kubectl -n kube-system get pods` 전부 Running, k6 5xx 0.
**실패 시**: `aws eks describe-addon --addon-name <x> --query addon.health`. `DEGRADED`면 이벤트를 남기고 이전 버전으로 되돌린다(§11).

---

## 6. green 노드 그룹 추가 (예상 3~6분)

tfvars:
```hcl
node_groups = {
  blue  = { kubernetes_version = "1.36" }
  green = { kubernetes_version = "1.37" }
}
```
```bash
cd terraform/20-eks
terraform plan -out=green.tfplan        # green 관련 생성만 (node group, launch template, IAM role 등). blue·cluster 변경 없음
../../loadtest/mark.sh "$RUN_ID" "green apply 시작"
terraform apply green.tfplan
../../loadtest/mark.sh "$RUN_ID" "green apply 끝"
cd ../..
kubectl get nodes -L node-group,eks.amazonaws.com/capacityType,topology.kubernetes.io/zone,node.kubernetes.io/instance-type
```
**확인**: 노드 6대. green 3대가 `v1.37.x`, Ready, **AZ 3개에 1대씩** (Prometheus PV AZ 포함).
**실패 시**: `aws eks describe-nodegroup --cluster-name retail-eks --nodegroup-name green --query 'nodegroup.[status,health]'`. Spot 용량 부족(`NodeCreationFailure`)이면 기다렸다가 다시 apply하거나, 비어 있는 AZ를 기록하고 진행 여부를 결정한다 (그 AZ의 Prometheus는 Pending이 된다).

---

## 7. blue cordon → drain (노드당 3~5분, 합계 약 15분)

### 7-1. blue 전체 cordon (먼저 한꺼번에)
```bash
BLUE=$(kubectl get nodes -l eks.amazonaws.com/nodegroup=blue -o jsonpath='{.items[*].metadata.name}')
echo $BLUE
loadtest/mark.sh "$RUN_ID" "blue cordon"
kubectl cordon $BLUE
```
이유: 한 대씩 cordon하면 쫓겨난 파드가 **아직 cordon 안 된 다른 blue 노드**로 가서 두 번 옮겨진다.

### 7-2. 한 대씩 drain (LBC 리더가 있는 노드는 마지막)
```bash
N=<blue 노드 이름>
loadtest/mark.sh "$RUN_ID" "drain 시작 $N"
kubectl drain "$N" --ignore-daemonsets --delete-emptydir-data --timeout=10m
loadtest/mark.sh "$RUN_ID" "drain 끝 $N"
```
- `--delete-emptydir-data`: 앱 차트가 `/tmp`에 emptyDir(Memory)을 쓴다. 없으면 drain이 거부된다.
- `Cannot evict pod as it would violate the pod's disruption budget` 반복은 **정상**이다: 옮겨 간 파드가 Ready(ui는 ALB Healthy까지)가 될 때까지 kubectl이 5초마다 재시도한다.

### 7-3. 다음 노드로 가기 전에 기다릴 것 (터미널 B)
```bash
for s in ui catalog carts orders checkout; do kubectl -n $s rollout status deploy/$s --timeout=5m; done
kubectl -n ui get pods -o wide                                   # READINESS GATES 1/1, 노드가 green
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text   # healthy 2개 (draining은 30초 뒤 사라짐)
kubectl get pdb -A | awk 'NR==1 || $5==0'                       # ALLOWED 0이 없어야 한다 (헤더만)
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
```
모두 만족하면 **60초 더 관찰**한 뒤 다음 노드. (MNG 업데이트도 파드마다 60초를 기다린다.)

**실패 시**
| 증상 | 확인 | 행동 |
|---|---|---|
| drain이 10분 타임아웃 | `kubectl get pods -A -o wide \| grep $N`, 남은 파드의 PDB | 새 파드가 Pending이면 `kubectl describe pod`(자원 부족/AZ). 억지로 `--disable-eviction` 하지 않는다 |
| ui 새 파드가 `READINESS GATES 0/1`에 머묾 | `kubectl -n ui get pod <p> -o yaml \| grep -A5 target-health`, `describe-target-health` | `Elb.InitialHealthChecking`이면 기다린다(약 20초). 계속 unhealthy면 헬스 체크 경로/보안 그룹 확인 |
| k6에 5xx | `results/$RUN_ID-console.log`의 시각·step·`server` | 진행은 계속하되 시각과 직전 이벤트를 기록한다 (판정은 끝나고) |

### 7-4. (C단계에서만) ALB가 타깃을 빼는 데 걸린 시간 재기
preStop 값을 정하려면 "파드 삭제 → ALB draining"까지 실제 지연이 필요하다. ui 파드가 있는 노드를 drain할 때 터미널 C에서:
```bash
while true; do echo "$(date -u +%T.%3N) $(aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text | tr '\n\t' ' :')"; sleep 1; done \
  | tee "loadtest/results/$RUN_ID-tg-health.log"
```
`kubectl -n ui get events --sort-by=.lastTimestamp | grep Killing`의 시각과 `draining`이 처음 보인 시각의 차이 = **preStop이 덮어야 할 시간**.

---

## 8. blue 삭제 (예상 5~10분)

tfvars:
```hcl
node_groups = {
  green = { kubernetes_version = "1.37" }
}
```
```bash
kubectl get pods -A -o wide | grep -E "$(echo $BLUE | tr ' ' '|')" | grep -v -E 'aws-node|kube-proxy|ebs-csi-node|eks-pod-identity-agent|node-exporter'   # DaemonSet 말고 남은 파드가 없어야 한다
cd terraform/20-eks
terraform plan -out=delete-blue.tfplan      # blue 관련 destroy만. green·cluster·addon 변경 없음
../../loadtest/mark.sh "$RUN_ID" "blue delete 시작"
terraform apply delete-blue.tfplan
../../loadtest/mark.sh "$RUN_ID" "blue delete 끝"
cd ../..
```
- **drain을 먼저 하는 이유**: 노드 그룹 삭제는 ASG 크기를 0으로 줄이는데, EKS 문서상 "desired를 줄일 때는 PDB를 지키지 않는다"(15분 뒤 강제 종료), 삭제 시 drain도 5분 뒤 강제 종료다. 비어 있는 노드만 지우게 해서 PDB 우회를 피한다.
- blue 노드 IAM 역할의 access entry는 EKS가 자동으로 지우지 않는다(문서). 역할은 Terraform이 지우므로 고아 entry가 남을 수 있다: `aws eks list-access-entries --cluster-name retail-eks` 확인 후 기록 (클러스터를 내리면 함께 사라진다).

**확인**: `kubectl get nodes` 3대 모두 green, v1.37. k6 계속 정상.

---

## 9. Spot 회수와 구분하기

측정 중 오류 시각이 `events.log`의 내 작업과 맞지 않으면 Spot 회수·리밸런스를 의심한다 (ADR-005). MNG Spot은 Capacity Rebalancing이 켜져 있어서 **리밸런스 권고를 받으면 EKS가 새 노드를 띄우고 옛 노드를 cordon/drain**한다. 2분 회수 통지가 먼저 오면 best-effort drain이다 (EKS 문서).

```bash
# 1) 내가 만들지 않은 노드 교체가 있었나 (노드 이름·생성 시각)
kubectl get nodes -L node-group --sort-by=.metadata.creationTimestamp
# 2) ASG 활동 내역: 원인(Cause)에 rebalance / Spot interruption이 적혀 있다
for ng in blue green; do
  ASG=$(aws eks describe-nodegroup --cluster-name retail-eks --nodegroup-name $ng --region ap-northeast-2 \
        --query 'nodegroup.resources.autoScalingGroups[0].name' --output text 2>/dev/null) || continue
  aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --region ap-northeast-2 --max-items 20 \
    --query 'Activities[].[StartTime,StatusCode,Description,Cause]' --output text
done
# 3) 종료된 인스턴스의 종료 이유: Server.SpotInstanceTermination 이면 Spot 회수
#    ⚠ 종료된 인스턴스는 describe-instances에 약 1시간만 남는다 → 오류를 본 즉시 조회한다 (ASG 활동 내역은 더 오래 남는다)
aws ec2 describe-instances --region ap-northeast-2 \
  --filters Name=tag:eks:cluster-name,Values=retail-eks Name=instance-state-name,Values=shutting-down,terminated \
  --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==`eks:nodegroup-name`]|[0].Value,StateReason.Code,StateReason.Message]' --output text
```
- 계획 밖 노드 종료 원인은 Spot만이 아니다: ASG **AZRebalance**(AZ 간 대수가 어긋나면 ASG가 한쪽을 늘리고 다른 쪽을 종료. EKS 문서상 이때 **PDB를 지키지 않고** 15분 뒤 강제 종료)도 Cause에 `AZRebalance`/"rebalance"로 나온다. Spot 용량 때문에 green이 한 AZ에 몰려 뜬 경우 생기기 쉽다 → §6에서 AZ 분포를 본 이유.
- 판정: 내 drain(§7)·삭제(§8)와 무관한 시각에 위 근거가 있으면 **"Spot 이벤트로 인한 오류"로 따로 집계**하고, 업그레이드 판정에서는 빼되 숨기지 않고 리포트에 적는다. 업그레이드 구간 안에서 겹치면 그 구간을 재측정 대상으로 표시한다.

---

## 10. 확인과 결과 기록 (약 10분)

k6가 끝날 때까지 기다리거나(DURATION), 업그레이드 후 **10분 이상** 정상 구간을 확보한 뒤 Ctrl+C (요약은 그래도 저장된다).

| # | 확인 | 명령 |
|---|---|---|
| 10-1 | 버전 | `aws eks describe-cluster ... --query cluster.version` = 1.37, `kubectl get nodes` 전부 v1.37 |
| 10-2 | ArgoCD 앱 | `kubectl -n argocd get applications` 11개 Synced/Healthy |
| 10-3 | 파드 재시작 | `kubectl get pods -A --sort-by='.status.containerStatuses[0].restartCount' \| tail` |
| 10-4 | 컨트롤러 로그 에러 | `kubectl -n kube-system logs deploy/aws-load-balancer-controller --since=2h \| grep -i error \| tail` |
| 10-5 | E2E | 브라우저로 주문 1건, SQS `ApproximateNumberOfMessages` 증가 |
| 10-6 | k6 판정 | `loadtest/results/$RUN_ID-report.md` |
| 10-7 | ALB 지표 | `loadtest/README.md` §5의 CloudWatch 명령 (측정 시간대) |
| 10-8 | Spot 이벤트 | §9 |

**결과 리포트**(작업 일지 `docs/worklog/YYYY-MM-DD-phase2-upgrade.md`)에 남길 것:
1. `report.md` 표 그대로 + 판정(PASS/FAIL)
2. 단계별 시각표 (`events.log`) + 단계별 소요 시간 (CP / 애드온 / green / drain 노드별 / 삭제)
3. 5xx·연결 오류가 있었다면: 시각, step, status, `server`, 직전 이벤트, CloudWatch `HTTPCode_ELB_502` 등과의 일치 여부, 원인 가설 → `TS-draft-*`
4. §2 사전 점검 출력(애드온 버전 전·후, insights)
5. Spot 이벤트 유무
6. 비용: 가동 시간 × 약 $0.35/h

---

## 11. 롤백 — 무엇을 되돌릴 수 있나

| 대상 | 되돌릴 수 있나 | 방법 |
|---|---|---|
| **노드 (blue 삭제 전)** | ✅ 쉽다 | `kubectl uncordon $BLUE` → green cordon/drain → tfvars에서 green 삭제 후 apply. 이것이 Blue/Green의 장점 |
| **노드 (blue 삭제 후)** | ✅ | tfvars에 `blue = { kubernetes_version = "1.36" }` 다시 추가 → apply → green drain → green 삭제 (1.36 kubelet은 1.37 컨트롤 플레인과 skew 허용) |
| **애드온** | ⚠ 수동 | `aws eks update-addon --cluster-name retail-eks --addon-name <x> --addon-version <§2-3의 현재값>`. Terraform은 `cluster_version`의 기본값을 다시 적용하려 하므로, 컨트롤 플레인을 함께 1.36으로 돌리거나 20-eks에 `addon_version` 고정을 추가해야 한다 (infra-core 변경) |
| **컨트롤 플레인** | ⚠ **업그레이드 후 7일 이내, 1단계만** | EKS 버전 롤백(2026 문서): 조건 = in-place로 올린 클러스터, ACTIVE, **노드가 1.36 이하**(green 1.37이면 먼저 노드를 1.36으로), 애드온 호환, `ROLLBACK_READINESS` insight에 ERROR 없음. `aws eks list-insights ... --filter '{"categories":["ROLLBACK_READINESS"]}'` → `aws eks update-cluster-version --name retail-eks --kubernetes-version 1.36`. 끝나면 tfvars `cluster_version = "1.36"`으로 맞추고 **plan에 클러스터 변경이 없는지** 확인. 7일이 지나면 불가 → 새 클러스터 |
| **이 프로젝트의 현실적 롤백** | ✅ | 클러스터를 매번 새로 만든다: `make down` → tfvars를 1.36/blue로 되돌림 → `make up-timed` (약 28분). 데이터(RDS 등)도 함께 다시 만들어진다 |

**컨트롤 플레인 롤백 순서** (이 순서를 지킨다. EKS 롤백은 애드온 버전을 되돌리지 않고, ROLLBACK_READINESS 검사에 kubelet·kube-proxy skew와 애드온 호환이 들어 있다 — Rollback 문서):
1. **노드를 1.36으로**: blue가 남아 있으면 green drain → green 삭제. blue를 지웠으면 `blue = { kubernetes_version = "1.36" }` 재추가 → apply → green drain → 삭제 (또는 `aws eks update-nodegroup-version --nodegroup-name green --kubernetes-version 1.36`, PDB를 지키는 MNG 롤링). 노드가 컨트롤 플레인 목표(1.36)보다 새로우면 안 된다.
2. **애드온을 §2-3에 기록한 "현재" 버전으로**: 특히 kube-proxy(API 서버보다 새로우면 안 됨 → 1.37용 kube-proxy는 1.36 API 서버에서 skew 위반). `for a in ...; do aws eks update-addon --cluster-name retail-eks --addon-name $a --addon-version <기록값> --region ap-northeast-2; done` → 모두 `ACTIVE`
3. **ROLLBACK_READINESS insight 확인**: `aws eks start-insights-refresh ...` → `aws eks list-insights --cluster-name retail-eks --region ap-northeast-2 --filter '{"categories":["ROLLBACK_READINESS"]}'` → ERROR/UNKNOWN 0 (`--force`는 쓰지 않는다)
4. **컨트롤 플레인**: `aws eks update-cluster-version --name retail-eks --kubernetes-version 1.36 --region ap-northeast-2` → `describe-update`가 `type: VersionRollback`, `Successful`
5. tfvars를 `cluster_version = "1.36"`, node_groups를 실제 상태와 같게 맞추고 `terraform plan`에 변경이 없는지 확인 (애드온 버전 차이가 보이면 기록)

- 롤백할 때도 k6를 켜 둔다 (롤백도 무중단이어야 한다).
- 에이전트 작업 지시서의 "컨트롤 플레인 다운그레이드 불가"는 **예전 사실**이다. 지금은 위 조건에서 가능하다 (EKS Rollback 문서, 2026-12-29 확인). 다만 Terraform(aws provider)이 버전 **감소**를 그대로 API로 보내는지는 확인하지 않았다 → CLI로 롤백하고 tfvars를 맞추는 방법을 쓴다.

---

## 12. 리허설 (C단계): 같은 버전 1.36에서 Blue/Green 교체

본 업그레이드(D단계) 전에, **되돌릴 수 없는 컨트롤 플레인 변경 없이** 5xx 위험이 가장 큰 구간(drain)을 먼저 재 본다.

1. `make up-timed` → §1 → §2 (기록)
2. §3: smoke → baseline 10분 → `DURATION=60m loadtest/run.sh rehearsal-bg`
3. tfvars `node_groups = { blue = {}, green = {} }` (둘 다 1.36) → plan(green 생성만) → apply → §6 확인
4. §7 (7-4 타깃 해제 지연 측정 포함) → §8 (`node_groups = { green = {} }`)
5. 추가 실험(선택, 같은 k6 실행 중): `kubectl -n ui rollout restart deploy/ui` 1회 → Phase 3 배포 경로의 기준선
6. k6 종료 → 리포트 → `make down`
7. **tfvars를 원래대로**(`cluster_version = "1.36"`, `node_groups` 줄 삭제) — 다음 `make up`이 green으로 뜨지 않게

C단계에서 판단할 것 (2026-12-29 1차: FAIL 41건 → 차트 fork. 아래는 **재리허설** 기준):
- **k6 리포트**(`*-report.md`)의 5xx·연결 오류가 0건 → D단계 진행. 실시간 감시 출력이 아니라 리포트로 판정한다 (TS-010)
- 7-4: 파드 Killing → ALB draining 지연이 preStop 15초보다 충분히 작은지 (1차 실측 약 2초)
- 계획 밖 Spot 회수에서 난 오류는 `events.log`와 ASG 활동으로 따로 집계한다 (§9)
- 500이 백엔드 파드 종료 시각에 남으면 keep-alive 경쟁(§0) → ui HTTP 클라이언트 idle 시간 조정을 검토
- 추가 실험 `rollout restart deploy/ui`: `maxUnavailable: 0`이라 ui 타깃이 **항상 2개 이상**이어야 한다

---

## 13. 시간과 비용 요약

| 단계 | 예상 시간 | 근거 |
|---|---|---|
| 재구축 `make up-timed` | 약 28분 | Phase 1 측정 28분 23초 |
| 준비·사전 점검 (§1~2) | 15~20분 | |
| k6 smoke + baseline | 약 12분 | |
| 컨트롤 플레인 (§4) | 10~15분 | AWS 문서 "several minutes". Phase 1 생성이 약 15분 |
| 애드온 (§5) | 5~10분 | 애드온 6개를 Terraform이 병렬로 갱신 (가장 느린 하나가 전체 시간) |
| green 추가 (§6) | 3~6분 | Phase 1 노드 그룹 생성 관찰 |
| blue drain (§7) | 약 20분 | 노드 3대 × (재스케줄 + Java 기동 30~60초 + ALB Healthy 약 20초 + 관찰 60초). preStop으로 파드 종료마다 15초 이상 늘어난다 |
| blue 삭제 (§8) | 5~10분 | 빈 노드 ASG 종료 |
| 확인·기록 (§10) | 10분 | |
| `make down` | 약 15분 | Phase 1 |

| 세션 | 클러스터 가동 | 비용 (약 $0.35/h, Phase 1 기준) |
|---|---|---|
| C단계 리허설 | 약 2시간 | 약 $0.7 (+ green·blue 겹치는 30분 동안 Spot 3대 추가, 수 센트) |
| D단계 본 업그레이드 | 약 2.5시간 | 약 $0.9 |
| 합계 | 4~5시간 | 약 $1.6~2 (EKS 표준 지원 $0.10/h 포함. 연장 지원이 아니므로 6배 요금 없음) |
