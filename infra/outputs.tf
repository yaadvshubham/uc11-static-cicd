# Terraform Outputs for UC11 Static Website Infrastructure

# Map outputs across all configured environments (staging, prod)
output "s3_bucket_names" {
  description = "Map of environment name to private S3 bucket name."
  value       = { for env, bucket in aws_s3_bucket.site : env => bucket.bucket }
}

output "cloudfront_distribution_ids" {
  description = "Map of environment name to CloudFront distribution ID."
  value       = { for env, dist in aws_cloudfront_distribution.site : env => dist.id }
}

output "cloudfront_urls" {
  description = "Map of environment name to HTTPS CloudFront distribution URL."
  value       = { for env, dist in aws_cloudfront_distribution.site : env => "https://${dist.domain_name}" }
}

# Direct convenience outputs for staging and prod
output "staging_s3_bucket" {
  description = "Staging S3 bucket name."
  value       = try(aws_s3_bucket.site["staging"].bucket, null)
}

output "prod_s3_bucket" {
  description = "Production S3 bucket name."
  value       = try(aws_s3_bucket.site["prod"].bucket, null)
}

output "staging_cloudfront_distribution_id" {
  description = "Staging CloudFront distribution ID."
  value       = try(aws_cloudfront_distribution.site["staging"].id, null)
}

output "prod_cloudfront_distribution_id" {
  description = "Production CloudFront distribution ID."
  value       = try(aws_cloudfront_distribution.site["prod"].id, null)
}

output "staging_cloudfront_url" {
  description = "Staging HTTPS CloudFront URL."
  value       = try("https://${aws_cloudfront_distribution.site["staging"].domain_name}", null)
}

output "prod_cloudfront_url" {
  description = "Production HTTPS CloudFront URL."
  value       = try("https://${aws_cloudfront_distribution.site["prod"].domain_name}", null)
}

# CI/CD outputs
output "pipeline_artifacts_bucket" {
  description = "Private S3 bucket used by CodePipeline to store build artifacts."
  value       = aws_s3_bucket.pipeline_artifacts.bucket
}

output "codebuild_project_names" {
  description = "Map of environment name to CodeBuild project name."
  value       = { for env, proj in aws_codebuild_project.site : env => proj.name }
}

output "codestar_connection_arn" {
  description = "GitHub CodeStar/CodeConnections ARN (if created or supplied)."
  value       = local.create_pipeline ? local.connection_arn : null
}

output "codepipeline_name" {
  description = "AWS CodePipeline name (created when var.github_repository is set)."
  value       = try(aws_codepipeline.static_site[0].name, null)
}

