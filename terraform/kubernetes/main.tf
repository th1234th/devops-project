locals {
  common_labels = {
    environment = var.environment
    managed-by  = "terraform"
    project     = "devops-lab"
  }
}

resource "kubernetes_namespace_v1" "argocd" {
  metadata {
    name   = var.argocd_namespace
    labels = local.common_labels
  }
}

# Argo CD deploys into this namespace with CreateNamespace=false.
resource "kubernetes_namespace_v1" "platform_lab" {
  metadata {
    name   = var.app_namespace
    labels = local.common_labels
  }
}

# Injected into the application pods via envFrom (helm/myapp `platformConfigMap`).
resource "kubernetes_config_map_v1" "platform_config" {
  metadata {
    name      = "platform-config"
    namespace = kubernetes_namespace_v1.platform_lab.metadata[0].name
    labels    = local.common_labels
  }

  data = {
    ENVIRONMENT = var.environment
    APPLICATION = "devops-lab"
    PLATFORM    = "minikube"
    MANAGED_BY  = "terraform"
  }
}
