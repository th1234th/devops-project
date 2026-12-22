output "argocd_namespace" {
  value = kubernetes_namespace_v1.argocd.metadata[0].name
}

output "monitoring_namespace" {
  value = kubernetes_namespace_v1.monitoring.metadata[0].name
}

output "app_namespaces" {
  value = { for env, ns in kubernetes_namespace_v1.app : env => ns.metadata[0].name }
}
