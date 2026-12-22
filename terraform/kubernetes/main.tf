locals {
  common_labels = {
    managed-by = "terraform"
    project    = "devops-lab"
  }

  # Pod Security Admission: reject pods that do not meet the "restricted" profile.
  psa_restricted = {
    "pod-security.kubernetes.io/enforce"         = "restricted"
    "pod-security.kubernetes.io/enforce-version" = "latest"
    "pod-security.kubernetes.io/warn"            = "restricted"
    "pod-security.kubernetes.io/audit"           = "restricted"
  }
}

resource "kubernetes_namespace_v1" "argocd" {
  metadata {
    name   = var.argocd_namespace
    labels = merge(local.common_labels, local.psa_restricted)
  }
}

# node-exporter needs hostNetwork/hostPID/hostPath, so this namespace is privileged.
resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = var.monitoring_namespace
    labels = merge(local.common_labels, {
      "pod-security.kubernetes.io/enforce" = "privileged"
      "pod-security.kubernetes.io/warn"    = "baseline"
    })
  }
}

# Argo CD deploys into these namespaces with CreateNamespace=false.
resource "kubernetes_namespace_v1" "app" {
  for_each = var.environments

  metadata {
    name = "platform-${each.key}"
    labels = merge(local.common_labels, local.psa_restricted, {
      environment = each.key
    })
  }
}

# Injected into the application pods via envFrom (helm/myapp `platformConfigMap`).
resource "kubernetes_config_map_v1" "platform_config" {
  for_each = var.environments

  metadata {
    name      = "platform-config"
    namespace = kubernetes_namespace_v1.app[each.key].metadata[0].name
    labels    = merge(local.common_labels, { environment = each.key })
  }

  data = {
    ENVIRONMENT = each.value.display_name
    APPLICATION = "devops-lab"
    PLATFORM    = "minikube"
    MANAGED_BY  = "terraform"
  }
}
