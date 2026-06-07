variable "aws_region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Base name for resources."
  type        = string
  default     = "hiive-sre-demo"
}

variable "vpc_cidr" {
  description = "VPC CIDR."
  type        = string
  default     = "10.42.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs. Use at least two AZs for EKS."
  type        = list(string)
  default     = ["10.42.0.0/20", "10.42.16.0/20", "10.42.32.0/20"]
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.32"
}

variable "node_instance_types" {
  description = "EKS managed node group instance types."
  type        = list(string)
  default     = ["m6i.large"]
}

variable "app_image" {
  description = "Private ECR image URI. Default uses ECR pull-through cache path for a public nginx image; validate/warm in your account."
  type        = string
  default     = null
}

variable "enable_datadog_monitors" {
  description = "Set true when Datadog provider credentials are configured."
  type        = bool
  default     = false
}

variable "datadog_notify" {
  description = "Datadog notification handle, for example @pagerduty-sre or @slack-sre-alerts."
  type        = string
  default     = "@slack-sre-alerts"
}
