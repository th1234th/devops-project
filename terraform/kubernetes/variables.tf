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

variable "app_namespace" {
  description = "Namespace where the application is deployed by Argo CD."
  type        = string
  default     = "platform-lab"
}

variable "argocd_namespace" {
  description = "Namespace where Argo CD is installed."
  type        = string
  default     = "argocd"
}

variable "environment" {
  description = "Environment name exposed to the application."
  type        = string
  default     = "development"
}
