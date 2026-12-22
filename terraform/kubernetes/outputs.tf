output "namespace_name" {
  value = kubernetes_namespace.platform_lab.metadata[0].name
}

output "config_map_name" {
  value = kubernetes_config_map.platform_config.metadata[0].name
}
