# -----------------------------------------------------------------------------
# Core & FinOps Tagging
# -----------------------------------------------------------------------------
variable "aws_region" {
  description = "AWS region where resources will be provisioned (keep consistent with tfvars examples and providers.tf)."
  type        = string
  default     = "eu-west-1"
}

variable "project_name" {
  description = "Project name prefix used for naming and tagging AWS resources (also used as the ECR namespace prefix)."
  type        = string
  default     = "online-boutique"
}

variable "environment" {
  description = "Deployment environment (e.g., lab, dev, prod)."
  type        = string
  default     = "lab"
}

variable "owner" {
  description = "Owner tag applied to all AWS resources for FinOps accountability."
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "Cost center tag applied to all AWS resources for billing allocation."
  type        = string
  default     = "portfolio-lab"
}

variable "github_repo" {
  description = "GitHub repository allowed to assume the ECR push IAM role via OIDC (format: OWNER/REPO)."
  type        = string
  default     = "mohamedeelwishy/cloud-store-platform"
}

# -----------------------------------------------------------------------------
# Networking & VPC Feature Flags
# -----------------------------------------------------------------------------
variable "vpc_cidr" {
  description = "CIDR block for the VPC (parameterized to avoid overlap with observability-hub during VPC peering)."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of Availability Zones. Leave empty to automatically select the first 2 available AZs."
  type        = list(string)
  default     = []
}

variable "single_nat_gateway" {
  description = "Use a single managed NAT Gateway across AZs to minimize AWS costs in lab environments. Ignored when use_nat_instance = true."
  type        = bool
  default     = true
}

variable "use_nat_instance" {
  description = "Use a single t4g.nano Spot NAT instance instead of managed NAT Gateway(s) for ultra-low-cost lab runs. Mutually exclusive with managed NAT Gateways."
  type        = bool
  default     = false
}

variable "nat_instance_type" {
  description = "EC2 instance type for the optional Spot NAT instance (ARM64 AL2023)."
  type        = string
  default     = "t4g.nano"
}

variable "create_isolated_db_subnets" {
  description = "Create empty isolated /24 subnets with a local-only route table ($0 cost scaffold for future RDS/ElastiCache)."
  type        = bool
  default     = true
}

variable "enable_interface_endpoints" {
  description = "Create paid Interface VPC Endpoints for ecr.api, ecr.dkr, sts, and ssm (false in lab, true in prod)."
  type        = bool
  default     = false
}

variable "enable_vpc_flow_logs" {
  description = "Enable VPC Flow Logs to CloudWatch Logs (false in lab to trim ingestion cost, true in prod)."
  type        = bool
  default     = false
}

variable "vpc_flow_log_retention_days" {
  description = "CloudWatch Logs retention (in days) for VPC Flow Logs when enabled."
  type        = number
  default     = 7
}

# -----------------------------------------------------------------------------
# EKS & Compute
# -----------------------------------------------------------------------------
variable "kubernetes_version" {
  description = "Kubernetes version for the EKS control plane. Keep on standard support to avoid $0.60/hr extended-support fees."
  type        = string
  default     = "1.35"
}

variable "enable_private_only_endpoint" {
  description = "Disable the public EKS API endpoint (requires VPN/bastion/SSM access). Default false for lab accessibility."
  type        = bool
  default     = false
}

variable "allow_public_api_from_anywhere" {
  description = "Explicit override allowing 0.0.0.0/0 in public_access_cidrs (for Moto/local testing only). Do not enable on real AWS."
  type        = bool
  default     = false
}

variable "public_access_cidrs" {
  description = "CIDR blocks allowed to access the public EKS API endpoint. Restrict to YOUR_IP/32 before running terraform apply on real AWS."
  type        = list(string)
  default     = []
}

variable "cluster_log_retention_days" {
  description = "CloudWatch Logs retention (in days) for EKS control plane logs."
  type        = number
  default     = 7
}

variable "enabled_cluster_log_types" {
  description = "EKS control plane log types to publish to CloudWatch Logs (set to [] in lab to minimize log ingestion costs)."
  type        = list(string)
  default     = ["api", "audit", "authenticator"]
}

variable "node_capacity_type" {
  description = "Capacity type for the EKS managed node group (SPOT in lab, ON_DEMAND in prod)."
  type        = string
  default     = "SPOT"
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
  description = "Root gp3 EBS volume size (in GiB) for EKS worker nodes."
  type        = number
  default     = 20
}

variable "enable_prefix_delegation" {
  description = "Enable VPC CNI IPv4 prefix delegation (ENABLE_PREFIX_DELEGATION=true) so t3.medium nodes can schedule more than ~17 pods."
  type        = bool
  default     = true
}

variable "warm_prefix_target" {
  description = "Number of warm /28 IPv4 prefixes reserved per node when prefix delegation is enabled."
  type        = number
  default     = 1
}

variable "addon_resolve_conflicts_on_update" {
  description = "Conflict resolution strategy when updating EKS managed add-ons (NONE, OVERWRITE, or PRESERVE)."
  type        = string
  default     = "PRESERVE"
}

# -----------------------------------------------------------------------------
# Future Expansion Flags (Scaffolded Only — No Paid Resources Provisioned)
# -----------------------------------------------------------------------------
variable "enable_rds" {
  description = "Placeholder flag for future RDS integration (Online Boutique does not use Postgres; leave false in lab)."
  type        = bool
  default     = false
}

variable "enable_elasticache" {
  description = "Placeholder flag for future ElastiCache Redis integration (in-cluster redis-cart is used in lab; leave false)."
  type        = bool
  default     = false
}

variable "enable_obs_hub" {
  description = "Placeholder flag documenting external observability-hub VPC Peering integration (leave false in standalone lab)."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# ECR Repositories
# -----------------------------------------------------------------------------
variable "ecr_repositories" {
  description = "List of microservice ECR repositories to create under <project_name>/<service>."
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
