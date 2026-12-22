variable "aws_region" {
  description = "AWS region where resources will be provisioned (keep consistent with terraform.tfvars.example and providers.tf)."
  type        = string
  default     = "eu-west-1"
}

variable "project_name" {
  description = "Project name prefix used for naming and tagging AWS resources."
  type        = string
  default     = "online-boutique"
}

variable "environment" {
  description = "Deployment environment (e.g., lab, dev, prod)."
  type        = string
  default     = "lab"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of Availability Zones. Leave empty to automatically select the first 2 available AZs."
  type        = list(string)
  default     = []
}

variable "single_nat_gateway" {
  description = "Use a single NAT Gateway across AZs to minimize AWS costs in lab/dev environments."
  type        = bool
  default     = true
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS control plane."
  type        = string
  default     = "1.31"
}

variable "public_access_cidrs" {
  description = "CIDR blocks allowed to access the public EKS API endpoint. Restrict to YOUR_IP/32 before running terraform apply on real AWS."
  type        = list(string)
}

variable "node_instance_types" {
  description = "EC2 instance types for the EKS managed node group."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  description = "Desired number of worker nodes in the EKS managed node group."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Minimum number of worker nodes in the EKS managed node group."
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum number of worker nodes in the EKS managed node group."
  type        = number
  default     = 4
}

variable "node_disk_size" {
  description = "Root EBS volume size (in GiB) for EKS worker nodes."
  type        = number
  default     = 20
}

variable "github_repo" {
  description = "GitHub repository allowed to assume the ECR push IAM role via OIDC (format: OWNER/REPO)."
  type        = string
  default     = "mohamedeelwishy/cloud-store-platform"
}

variable "ecr_repositories" {
  description = "List of microservice ECR repositories to create."
  type        = list(string)
  default = [
    "adservice",
    "cartservice",
    "checkoutservice",
    "currencyservice",
    "emailservice",
    "frontend",
    "loadgenerator",
    "paymentservice",
    "productcatalogservice",
    "recommendationservice",
    "shippingservice",
  ]
}

