terraform {
  required_version = ">= 1.5.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30.0, < 3.0.0"
    }
  }

  # State lives in a Secret in the cluster (with a Lease-based lock).
  # Backend blocks cannot use variables: keep in sync with var.kubeconfig_path/var.kube_context.
  backend "kubernetes" {
    config_path    = "~/.kube/config"
    config_context = "devops-lab"
    namespace      = "kube-system"
    secret_suffix  = "devops-lab"
  }
}
