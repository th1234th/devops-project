PROFILE   ?= devops-lab
ENV       ?= dev
NAMESPACE ?= platform-$(ENV)
IMAGE     ?= ghcr.io/th1234th/devops-web
TAG       ?= $(shell sed -nE 's/^  tag: "?([^"]+)"?/\1/p' helm/myapp/values-$(ENV).yaml)
HOST      ?= $(if $(filter prod,$(ENV)),myapp.local,$(ENV).myapp.local)
KUBECTL   := kubectl --context $(PROFILE)
BIN_DIR   ?= $(HOME)/.local/bin

HADOLINT_IMAGE    := hadolint/hadolint:v2.17.0
KUBECONFORM_IMAGE := ghcr.io/yannh/kubeconform:v0.8.0
TRIVY_IMAGE       := aquasec/trivy:0.77.0
KUBESEAL_VERSION  := 0.41.2
COSIGN_VERSION    := 3.1.7
CRD_SCHEMAS       := https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show available targets (most accept ENV=dev|prod)
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

.PHONY: bootstrap
bootstrap: trust-ca addons terraform argocd root argocd-password ## Set up the whole platform on Minikube

.PHONY: tools
tools: ## Install kubeseal and cosign into ~/.local/bin
	mkdir -p $(BIN_DIR)
	curl -fsSL https://github.com/bitnami-labs/sealed-secrets/releases/download/v$(KUBESEAL_VERSION)/kubeseal-$(KUBESEAL_VERSION)-linux-amd64.tar.gz \
	  | tar -xz -C $(BIN_DIR) kubeseal
	curl -fsSL -o $(BIN_DIR)/cosign https://github.com/sigstore/cosign/releases/download/v$(COSIGN_VERSION)/cosign-linux-amd64
	chmod 755 $(BIN_DIR)/kubeseal $(BIN_DIR)/cosign

.PHONY: trust-ca
trust-ca: ## Trust the corporate CA inside the Minikube node
	scripts/minikube-trust-ca.sh

.PHONY: addons
addons: ## Enable required Minikube addons (ingress, metrics-server for the HPA)
	minikube -p $(PROFILE) addons enable ingress
	minikube -p $(PROFILE) addons enable metrics-server

.PHONY: terraform
terraform: ## Create namespaces (PSA labels) and per-env ConfigMaps; state in the cluster
	cd terraform/kubernetes && terraform init -input=false && terraform apply

.PHONY: argocd
argocd: ## Install the pinned Argo CD release
	$(KUBECTL) apply -k argocd/install --server-side --force-conflicts
	$(KUBECTL) -n argocd rollout status deploy/argocd-server --timeout=300s

.PHONY: root
root: ## Register the app-of-apps (everything else is synced from Git)
	$(KUBECTL) apply -f argocd/root.yaml

.PHONY: argocd-password
argocd-password: ## Rotate the Argo CD admin password (stored in ~/.config/devops-lab)
	scripts/argocd-rotate-admin-password.sh

.PHONY: seal-grafana
seal-grafana: ## (Re)generate the Grafana admin SealedSecret for this cluster
	scripts/seal-grafana-admin.sh

.PHONY: image
image: ## Build the application image locally
	docker build -t $(IMAGE):$(TAG) app

.PHONY: load
load: image ## Build and load the image into Minikube (no registry needed)
	minikube -p $(PROFILE) image load $(IMAGE):$(TAG)

.PHONY: lint
lint: ## Run the same checks as CI
	docker run --rm -i $(HADOLINT_IMAGE) < app/Dockerfile
	rm -rf .rendered && mkdir -p .rendered
	for env in dev prod; do \
	  helm lint helm/myapp --strict -f helm/myapp/values-$$env.yaml && \
	  helm template myapp helm/myapp -n platform-$$env -f helm/myapp/values-$$env.yaml \
	    --set metrics.serviceMonitor.enabled=true > .rendered/myapp-$$env.yaml || exit 1; \
	done
	docker run --rm -v "$(CURDIR):/work" -w /work $(KUBECONFORM_IMAGE) -strict -summary \
	  -schema-location default -schema-location '$(CRD_SCHEMAS)' .rendered/ argocd/root.yaml argocd/apps/
	rm -rf .rendered
	cd terraform/kubernetes && terraform fmt -check -recursive && terraform validate
	for env in dev prod; do \
	  docker run --rm -v "$(CURDIR):/work:ro" -w /work $(TRIVY_IMAGE) config --quiet \
	    --severity HIGH,CRITICAL --exit-code 1 --skip-dirs terraform/kubernetes/.terraform \
	    --helm-values helm/myapp/values-$$env.yaml . || exit 1; \
	done

.PHONY: scan
scan: image ## Scan the image for HIGH/CRITICAL vulnerabilities
	trivy image --severity CRITICAL,HIGH --ignore-unfixed --exit-code 1 $(IMAGE):$(TAG)

.PHONY: verify-image
verify-image: ## Verify the cosign signature of the image deployed to ENV
	cosign verify $(IMAGE):$(TAG) \
	  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
	  --certificate-identity https://github.com/th1234th/devops-project/.github/workflows/release.yaml@refs/heads/main \
	  > /dev/null && echo "$(IMAGE):$(TAG): signature verified"

.PHONY: test
test: ## Smoke-test the app of ENV through the ingress
	curl -fsS -H "Host: $(HOST)" http://$$(minikube -p $(PROFILE) ip)/

LOAD_SECONDS     ?= 120
LOAD_CONCURRENCY ?= 32
.PHONY: loadtest
loadtest: ## Load ENV through the ingress and show the HPA (use ENV=prod)
	@ip=$$(minikube -p $(PROFILE) ip); \
	echo "Loading http://$(HOST) for $(LOAD_SECONDS)s ($(LOAD_CONCURRENCY) workers)..."; \
	timeout $(LOAD_SECONDS) sh -c 'seq 1000000000 | xargs -P $(LOAD_CONCURRENCY) -n 200 sh -c "for i in \"\$$@\"; do curl -s -o /dev/null -H \"Host: $(HOST)\" http://'$$ip'/; done" _' || true; \
	$(KUBECTL) -n $(NAMESPACE) get hpa

.PHONY: grafana
grafana: ## Open Grafana on http://localhost:3000 (password in ~/.config/devops-lab)
	$(KUBECTL) -n monitoring port-forward svc/monitoring-grafana 3000:80

.PHONY: prometheus
prometheus: ## Open Prometheus on http://localhost:9090
	$(KUBECTL) -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
