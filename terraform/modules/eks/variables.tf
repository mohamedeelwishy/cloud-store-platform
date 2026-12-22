variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS control plane."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where the EKS cluster will be deployed."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for EKS worker nodes."
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Public subnet IDs for load balancers and control plane ENIs."
  type        = list(string)
}

variable "allow_public_api_from_anywhere" {
  description = "Explicit override allowing 0.0.0.0/0 in public_access_cidrs (for Moto/local testing only). Do not enable on real AWS."
  type        = bool
  default     = false
}

variable "public_access_cidrs" {
  description = "List of CIDR blocks allowed to reach the public EKS API endpoint. Restrict to YOUR_IP/32 before running terraform apply on real AWS."
  type        = list(string)

  validation {
    condition     = var.allow_public_api_from_anywhere || !contains(var.public_access_cidrs, "0.0.0.0/0")
    error_message = "public_access_cidrs must not include 0.0.0.0/0 unless allow_public_api_from_anywhere is explicitly set to true (e.g., for Moto/local testing)."
  }
}

variable "node_instance_types" {
  description = "EC2 instance types for the managed node group."
  type        = list(string)
}

variable "node_desired_size" {
  description = "Desired number of worker nodes."
  type        = number
}

variable "node_min_size" {
  description = "Minimum number of worker nodes."
  type        = number
}

variable "node_max_size" {
  description = "Maximum number of worker nodes."
  type        = number
}

variable "node_disk_size" {
  description = "Root EBS volume size (GiB) for worker nodes."
  type        = number
}

variable "node_capacity_type" {
  description = "Capacity type for the EKS managed node group (SPOT for lab cost savings or ON_DEMAND for stability)."
  type        = string
  default     = "SPOT"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be either \"ON_DEMAND\" or \"SPOT\"."
  }
}

variable "addon_resolve_conflicts_on_update" {
  description = "How to resolve parameter value conflicts when updating an EKS add-on."
  type        = string
  default     = "PRESERVE"

  validation {
    condition     = contains(["NONE", "OVERWRITE", "PRESERVE"], var.addon_resolve_conflicts_on_update)
    error_message = "addon_resolve_conflicts_on_update must be one of \"NONE\", \"OVERWRITE\", or \"PRESERVE\"."
  }
}

