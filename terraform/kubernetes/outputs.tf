output "argocd_namespace" {
  value = kubernetes_namespace_v1.argocd.metadata[0].name
}

output "namespace_name" {
  value = kubernetes_namespace_v1.platform_lab.metadata[0].name
}

output "config_map_name" {
  value = kubernetes_config_map_v1.platform_config.metadata[0].name
}
