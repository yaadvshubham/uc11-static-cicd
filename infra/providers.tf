# Terraform & AWS Provider Configuration for UC11: Static Website CI/CD

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

# Configure the AWS provider using the region variable.
# Credentials are read from your local AWS CLI profile / environment variables (never hardcoded).
provider "aws" {
  region = var.region
}

