module "vpc" {
  source = "./modules/vpc"

  name                        = local.cluster_name
  cluster_name                = local.cluster_name
  aws_region                  = var.aws_region
  vpc_cidr                    = var.vpc_cidr
  availability_zones          = local.azs
  single_nat_gateway          = var.single_nat_gateway
  use_nat_instance            = var.use_nat_instance
  nat_instance_type           = var.nat_instance_type
  create_isolated_db_subnets  = var.create_isolated_db_subnets
  enable_interface_endpoints  = var.enable_interface_endpoints
  enable_vpc_flow_logs        = var.enable_vpc_flow_logs
  vpc_flow_log_retention_days = var.vpc_flow_log_retention_days
}

module "ecr" {
  source = "./modules/ecr"

  name_prefix  = var.project_name
  repositories = var.ecr_repositories
}

module "eks" {
  source = "./modules/eks"

  cluster_name                   = local.cluster_name
  kubernetes_version             = var.kubernetes_version
  vpc_id                         = module.vpc.vpc_id
  private_subnet_ids             = module.vpc.private_subnet_ids
  public_subnet_ids              = module.vpc.public_subnet_ids
  enable_private_only_endpoint   = var.enable_private_only_endpoint
  allow_public_api_from_anywhere = var.allow_public_api_from_anywhere
  public_access_cidrs            = var.public_access_cidrs
  cluster_log_retention_days     = var.cluster_log_retention_days
  enabled_cluster_log_types      = var.enabled_cluster_log_types

  node_capacity_type                = var.node_capacity_type
  node_instance_types               = var.node_instance_types
  node_desired_size                 = var.node_desired_size
  node_min_size                     = var.node_min_size
  node_max_size                     = var.node_max_size
  node_disk_size                    = var.node_disk_size
  enable_prefix_delegation          = var.enable_prefix_delegation
  warm_prefix_target                = var.warm_prefix_target
  addon_resolve_conflicts_on_update = var.addon_resolve_conflicts_on_update
}
