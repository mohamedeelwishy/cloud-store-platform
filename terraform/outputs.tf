output "vpc_id" {
  description = "ID of the provisioned VPC."
  value       = module.vpc.vpc_id
}

output "vpc_cidr_block" {
  description = "CIDR block of the provisioned VPC (for non-overlapping VPC peering with observability-hub)."
  value       = module.vpc.vpc_cidr_block
}

output "private_subnet_ids" {
  description = "IDs of the private EKS subnets."
  value       = module.vpc.private_subnet_ids
}

output "public_subnet_ids" {
  description = "IDs of the public subnets."
  value       = module.vpc.public_subnet_ids
}

output "isolated_db_subnet_ids" {
  description = "IDs of the isolated DB subnets (empty $0 scaffold when create_isolated_db_subnets = true)."
  value       = module.vpc.isolated_db_subnet_ids
}

output "private_route_table_ids" {
  description = "IDs of the private route tables (for adding VPC peering routes)."
  value       = module.vpc.private_route_table_ids
}

output "nat_instance_id" {
  description = "ID of the optional Spot NAT instance (null when using managed NAT Gateway)."
  value       = module.vpc.nat_instance_id
}

output "interface_endpoint_ids" {
  description = "Map of Interface VPC Endpoint service names to IDs (empty when enable_interface_endpoints = false)."
  value       = module.vpc.interface_endpoint_ids
}

output "vpc_flow_log_group_name" {
  description = "CloudWatch Log Group name for VPC Flow Logs (null when enable_vpc_flow_logs = false)."
  value       = module.vpc.vpc_flow_log_group_name
}

output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint for the EKS Kubernetes API server."
  value       = module.eks.cluster_endpoint
}

output "cluster_version" {
  description = "Kubernetes version of the EKS cluster."
  value       = module.eks.cluster_version
}

output "oidc_provider_arn" {
  description = "ARN of the EKS IAM OIDC provider for IRSA."
  value       = module.eks.oidc_provider_arn
}

output "oidc_provider_url" {
  description = "URL of the EKS IAM OIDC provider."
  value       = module.eks.oidc_provider_url
}

output "ebs_csi_driver_role_arn" {
  description = "IAM Role ARN for the AWS EBS CSI Driver (IRSA)."
  value       = module.eks.ebs_csi_driver_role_arn
}

output "aws_load_balancer_controller_role_arn" {
  description = "IAM Role ARN for the AWS Load Balancer Controller (IRSA)."
  value       = module.eks.aws_load_balancer_controller_role_arn
}

output "ecr_repository_urls" {
  description = "Map of microservice names to their ECR repository URLs."
  value       = module.ecr.repository_urls
}

output "github_actions_ecr_push_role_arn" {
  description = "IAM Role ARN for GitHub Actions to push images to ECR via OIDC."
  value       = aws_iam_role.github_actions_ecr_push.arn
}

output "configure_kubectl" {
  description = "Command to configure kubectl for the provisioned EKS cluster."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}
