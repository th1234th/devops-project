variable "kubeconfig_path" {
  description = "Path to the kubeconfig file."
  type        = string
  default     = "~/.kube/config"
}

variable "kube_context" {
  description = "Kubeconfig context of the target cluster."
  type        = string
  default     = "devops-lab"
}

variable "argocd_namespace" {
  description = "Namespace where Argo CD is installed."
  type        = string
  default     = "argocd"
}

variable "monitoring_namespace" {
  description = "Namespace of the Prometheus/Grafana stack."
  type        = string
  default     = "monitoring"
}

variable "environments" {
  description = "Application environments: one namespace (platform-<key>) each, deployed by Argo CD."
  type = map(object({
    display_name = string
  }))
  default = {
    dev  = { display_name = "development" }
    prod = { display_name = "production" }
  }
}
