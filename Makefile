PROFILE   ?= devops-lab
NAMESPACE ?= platform-lab
IMAGE     ?= ghcr.io/th1234th/devops-web
TAG       ?= $(shell sed -nE 's/^  tag: "?([^"]+)"?/\1/p' helm/myapp/values.yaml)
HOST      ?= myapp.local
KUBECTL   := kubectl --context $(PROFILE)

HADOLINT_IMAGE    := hadolint/hadolint:v2.17.0
KUBECONFORM_IMAGE := ghcr.io/yannh/kubeconform:v0.8.0
TRIVY_IMAGE       := aquasec/trivy:0.77.0

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show available targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

.PHONY: bootstrap
bootstrap: trust-ca addons terraform argocd app ## Set up the whole platform on Minikube

.PHONY: trust-ca
trust-ca: ## Trust the corporate CA inside the Minikube node
	scripts/minikube-trust-ca.sh

.PHONY: addons
addons: ## Enable required Minikube addons
	minikube -p $(PROFILE) addons enable ingress

.PHONY: terraform
terraform: ## Create namespaces and platform ConfigMap
	cd terraform/kubernetes && terraform init -input=false && terraform apply

.PHONY: argocd
argocd: ## Install the pinned Argo CD release
	$(KUBECTL) apply -k argocd/install --server-side --force-conflicts
	$(KUBECTL) -n argocd rollout status deploy/argocd-server --timeout=300s

.PHONY: app
app: ## Register the Argo CD project and application
	$(KUBECTL) apply -f argocd/project.yaml -f argocd/myapp.yaml

.PHONY: image
image: ## Build the application image locally
	docker build -t $(IMAGE):$(TAG) app

.PHONY: load
load: image ## Build and load the image into Minikube (no registry needed)
	minikube -p $(PROFILE) image load $(IMAGE):$(TAG)

.PHONY: lint
lint: ## Run the same checks as CI
	docker run --rm -i $(HADOLINT_IMAGE) < app/Dockerfile
	helm lint helm/myapp --strict
	helm template myapp helm/myapp -n $(NAMESPACE) | docker run --rm -i $(KUBECONFORM_IMAGE) -strict -summary -
	cd terraform/kubernetes && terraform fmt -check -recursive && terraform validate

.PHONY: scan
scan: image ## Scan the image for HIGH/CRITICAL vulnerabilities
	trivy image --severity CRITICAL,HIGH --ignore-unfixed --exit-code 1 $(IMAGE):$(TAG)

.PHONY: test
test: ## Smoke-test the app through the ingress
	curl -fsS -H "Host: $(HOST)" http://$$(minikube -p $(PROFILE) ip)/
