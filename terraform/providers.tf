terraform {
  required_version = ">= 1.5.0"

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
  # Pre-create the encrypted S3 bucket (versioning enabled) and the DynamoDB table
  # "terraform-state-locks" (partition key: LockID, type: String) before running terraform init.
  # backend "s3" {
  #   bucket         = "<your-terraform-state-bucket>"
  #   key            = "online-boutique/terraform.tfstate"
  #   region         = "eu-west-1"
  #   dynamodb_table = "terraform-state-locks"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

