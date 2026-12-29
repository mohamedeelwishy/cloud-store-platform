terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  # Optional: Uncomment and configure for remote S3 state in team/CI environments.
  # Terraform >= 1.10 supports native S3 lockfiles (use_lockfile = true), so no
  # DynamoDB table is required. Pre-create an encrypted, versioned S3 bucket before
  # running `terraform init -reconfigure`.
  # (If using Terraform < 1.10, replace `use_lockfile = true` with
  #  `dynamodb_table = "terraform-state-locks"`.)
  #
  # backend "s3" {
  #   bucket       = "<your-terraform-state-bucket>"
  #   key          = "online-boutique/terraform.tfstate"
  #   region       = "eu-west-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "terraform"
      CostCenter  = var.cost_center
      Repo        = var.github_repo
    }
  }
}
