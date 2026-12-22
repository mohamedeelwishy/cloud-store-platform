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
  description = "Whether to provision a single NAT Gateway (cost-optimized) or one per AZ."
  type        = bool
  default     = true
}

