# Input Variables for UC11 Multi-Environment Static Website Infrastructure

variable "project_name" {
  description = "Base name used for naming S3 buckets, CloudFront OACs, and resource tags."
  type        = string
  default     = "uc11-dept-portal"
}

variable "region" {
  description = "AWS region where the S3 buckets and regional resources will be created."
  type        = string
  default     = "us-east-1"
}

variable "environments" {
  description = "List of deployment environments to provision (each gets its own S3 bucket and CloudFront distribution)."
  type        = list(string)
  default     = ["staging", "prod"]
}

variable "acm_certificate_arn" {
  description = "Optional ACM certificate ARN (must be in us-east-1 for CloudFront). Leave empty to use the default CloudFront certificate."
  type        = string
  default     = ""
}

variable "github_repository" {
  description = "GitHub repository in 'owner/repo' format (e.g., 'username/uc11-static-cicd'). Leave empty to skip creating CodePipeline until your GitHub repo is ready."
  type        = string
  default     = ""
}

variable "github_branch" {
  description = "GitHub branch that triggers the CI/CD pipeline."
  type        = string
  default     = "main"
}

variable "codestar_connection_arn" {
  description = "Optional existing AWS CodeConnections/CodeStar connection ARN for GitHub. Leave empty to create a new connection when github_repository is set."
  type        = string
  default     = ""
}

