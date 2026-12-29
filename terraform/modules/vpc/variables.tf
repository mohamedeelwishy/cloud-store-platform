variable "aws_region" {
  description = "AWS region used for regional VPC endpoint service names."
  type        = string
}

variable "name" {
  description = "Name prefix for VPC resources."
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name for Kubernetes subnet discovery tags."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
}

variable "availability_zones" {
  description = "List of Availability Zones for subnets."
  type        = list(string)
}

variable "single_nat_gateway" {
  description = "Whether to provision a single managed NAT Gateway (cost-optimized) or one per AZ."
  type        = bool
  default     = true
}

variable "use_nat_instance" {
  description = "Provision a single t4g.nano Spot NAT instance instead of managed NAT Gateway(s). Mutually exclusive with multi-AZ managed NAT."
  type        = bool
  default     = false

  validation {
    condition     = !(var.use_nat_instance && !var.single_nat_gateway)
    error_message = "use_nat_instance = true is supported only for single-AZ lab mode (set single_nat_gateway = true)."
  }
}

variable "nat_instance_type" {
  description = "EC2 instance type for the optional Spot NAT instance (ARM64 AL2023)."
  type        = string
  default     = "t4g.nano"
}

variable "nat_instance_spot" {
  description = "Run the optional NAT instance on one-time Spot capacity (true) or On-Demand (false for stability)."
  type        = bool
  default     = true
}

variable "create_isolated_db_subnets" {
  description = "Create empty isolated /24 subnets with a local-only route table ($0 cost scaffold)."
  type        = bool
  default     = true
}

variable "enable_interface_endpoints" {
  description = "Create Interface VPC Endpoints for ecr.api, ecr.dkr, sts, and ssm."
  type        = bool
  default     = false
}

variable "enable_vpc_flow_logs" {
  description = "Enable VPC Flow Logs to CloudWatch Logs."
  type        = bool
  default     = false
}

variable "vpc_flow_log_retention_days" {
  description = "CloudWatch Logs retention (days) for VPC Flow Logs."
  type        = number
  default     = 7
}
