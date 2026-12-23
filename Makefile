# 사용법: make backend → make bootstrap(최초 1회) → make up / make down
# 두 사람 모두 aws configure sso 프로필 이름을 awsproject로 맞춘다 (ADR-012)
export AWS_PROFILE ?= awsproject

LAYERS     := 10-network 20-eks 30-data 40-platform
TF_DIR     := terraform
ACCOUNT_ID  = $(shell aws sts get-caller-identity --query Account --output text)

.PHONY: backend bootstrap up down plan sync-vault $(LAYERS)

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

# 40-platform destroy 전에 ArgoCD 앱 삭제로 ALB 정리 (docs/03-cost-guardrails.md §4)
down:
	-kubectl delete applications.argoproj.io --all -n argocd --wait=true --timeout=10m
	@for l in $$(echo $(LAYERS) | tr ' ' '\n' | sort -r); do \
		$(MAKE) init-$$l >/dev/null && (cd $(TF_DIR)/$$l && terraform destroy -auto-approve) || exit 1; \
	done

# docs/ → Obsidian 볼트 10_Projects/05.EKS (레포가 원본)
sync-vault:
	python3 -I scripts/sync-vault.py
