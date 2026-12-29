output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "CIDR block of the VPC (useful for VPC peering with non-overlapping CIDRs such as observability-hub)."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "List of public subnet IDs."
  value       = [for az in var.availability_zones : aws_subnet.public[az].id]
}

output "private_subnet_ids" {
  description = "List of private EKS subnet IDs."
  value       = [for az in var.availability_zones : aws_subnet.private[az].id]
}

output "isolated_db_subnet_ids" {
  description = "List of isolated DB subnet IDs (empty when create_isolated_db_subnets = false)."
  value       = var.create_isolated_db_subnets ? [for az in var.availability_zones : aws_subnet.isolated_db[az].id] : []
}

output "private_route_table_ids" {
  description = "List of private route table IDs (useful for adding VPC peering routes)."
  value       = aws_route_table.private[*].id
}

output "nat_instance_id" {
  description = "ID of the optional Spot NAT instance (null when using managed NAT Gateway)."
  value       = var.use_nat_instance ? aws_instance.nat[0].id : null
}

output "interface_endpoint_ids" {
  description = "Map of enabled Interface VPC Endpoint services to their IDs."
  value       = { for k, v in aws_vpc_endpoint.interface : k => v.id }
}

output "vpc_flow_log_group_name" {
  description = "CloudWatch Log Group name for VPC Flow Logs (null when disabled)."
  value       = var.enable_vpc_flow_logs ? aws_cloudwatch_log_group.flow_logs[0].name : null
}
