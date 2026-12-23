# 사용법: make backend → make bootstrap(최초 1회) → make up / make down
# 두 사람 모두 aws configure sso 프로필 이름을 awsproject로 맞춘다 (ADR-012)
export AWS_PROFILE ?= awsproject

LAYERS     := 10-network 20-eks 30-data 40-platform
TF_DIR     := terraform
ACCOUNT_ID  = $(shell aws sts get-caller-identity --query Account --output text)
CLUSTER    := retail-eks
REGION     := ap-northeast-2
ARGO       := kubectl -n argocd

.PHONY: backend bootstrap up down down-k8s down-infra plan sync-vault $(LAYERS)

backend:
	sed 's/<ACCOUNT_ID>/$(ACCOUNT_ID)/' $(TF_DIR)/backend.hcl.example > $(TF_DIR)/backend.hcl

# bootstrap state도 같은 버킷의 bootstrap/terraform.tfstate에 있다 (최초 생성 절차는 bootstrap/versions.tf 주석)
bootstrap: init-bootstrap
	cd $(TF_DIR)/bootstrap && terraform apply

init-%:
	cd $(TF_DIR)/$* && terraform init -reconfigure \
		-backend-config=../backend.hcl -backend-config="key=$*/terraform.tfstate"

$(LAYERS): %: init-%
	cd $(TF_DIR)/$* && terraform apply -auto-approve

up: $(LAYERS)

plan:
	@for l in $(LAYERS); do $(MAKE) init-$$l >/dev/null && (cd $(TF_DIR)/$$l && terraform plan) ; done

down: down-k8s down-infra

# 1) 클러스터 안 정리: 컨트롤러가 살아 있을 때 그들이 만든 AWS 리소스(ALB, EBS)를 지우게 한다
#    root에는 finalizer가 없어 지워도 하위 앱이 남고 재생성만 멈춘다. 하위 앱은 finalizer로 리소스 삭제를 기다린다
#    LBC는 마지막에 지운다 (Ingress → ALB 정리를 LBC가 해야 한다). 클러스터가 이미 없으면 make down-infra만 실행한다
down-k8s:
	aws eks update-kubeconfig --name $(CLUSTER) --region $(REGION) >/dev/null
	$(ARGO) delete application root --ignore-not-found --wait=true --timeout=5m
	$(ARGO) delete applicationset retail --ignore-not-found --cascade=foreground --wait=true --timeout=15m
	@if kubectl get ingress -A -o name | grep -q .; then echo "Ingress가 남아 있음: ALB 정리를 확인하세요"; exit 1; fi
	$(ARGO) delete applicationset external-secrets-store --ignore-not-found --cascade=foreground --wait=true --timeout=5m
	@# Prometheus CR의 finalizer는 오퍼레이터가 떼야 한다. 오퍼레이터가 살아 있을 때 CR부터 지운다 (TS-006)
	@# 자동 동기화를 먼저 끄지 않으면 ArgoCD selfHeal이 지운 CR을 다시 만든다
	-@$(ARGO) patch application kube-prometheus-stack --type=merge -p '{"spec":{"syncPolicy":null}}' 2>/dev/null
	-kubectl -n monitoring delete prometheus,alertmanager --all --ignore-not-found --wait=true --timeout=5m 2>/dev/null
	$(ARGO) delete application external-secrets argo-rollouts kube-prometheus-stack --ignore-not-found --wait=true --timeout=10m
	@if kubectl get pv -o name | grep -q .; then kubectl wait --for=delete pv --all --timeout=5m; fi
	$(ARGO) delete applicationset aws-load-balancer-controller --ignore-not-found --cascade=foreground --wait=true --timeout=5m
	@test -z "$$($(ARGO) get applications -o name)" || { echo "Application이 남아 있음 (40 destroy 시 argocd ns가 Terminating에 걸림)"; exit 1; }
	@test -z "$$(aws elbv2 describe-load-balancers --region $(REGION) --query "LoadBalancers[?starts_with(LoadBalancerName,'k8s-retail')].LoadBalancerName" --output text)" || { echo "ALB가 남아 있음"; exit 1; }
	@test -z "$$(aws ec2 describe-security-groups --region $(REGION) --filters Name=tag:elbv2.k8s.aws/cluster,Values=$(CLUSTER) --query 'SecurityGroups[].GroupId' --output text)" || { echo "LBC 보안 그룹이 남아 있음"; exit 1; }

# 2) Terraform 레이어를 역순으로 삭제 (bootstrap은 상시 유지라 제외)
down-infra:
	@for l in $$(echo $(LAYERS) | tr ' ' '\n' | sort -r); do \
		$(MAKE) init-$$l >/dev/null && (cd $(TF_DIR)/$$l && terraform destroy -auto-approve) || exit 1; \
	done

# docs/ → Obsidian 볼트 10_Projects/05.EKS (레포가 원본)
sync-vault:
	python3 -I scripts/sync-vault.py
