resource "kubernetes_namespace" "platform_lab" {
  metadata {
    name = "platform-lab"

    labels = {
      environment = "development"
      managed-by  = "terraform"
      project     = "devops-lab"
    }
  }
}

resource "kubernetes_config_map" "platform_config" {
  metadata {
    name      = "platform-config"
    namespace = kubernetes_namespace.platform_lab.metadata[0].name
  }

  data = {
    ENVIRONMENT = "development"
    APPLICATION = "devops-lab"
    PLATFORM    = "minikube"
    MANAGED_BY  = "terraform"
  }
}
