# Multi-Environment Private S3 Buckets + CloudFront + OAC for UC11

# Look up the current AWS Account ID so S3 bucket names are globally unique
data "aws_caller_identity" "current" {}

# Shared resource tags applied across every environment resource
locals {
  common_tags = {
    Project   = var.project_name
    Course    = "IT317E-UC11"
    ManagedBy = "Terraform"
  }
}

# ------------------------------------------------------------------------------
# 1. Private S3 Buckets (one per environment: staging, prod)
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "site" {
  for_each = toset(var.environments)

  bucket = "${var.project_name}-${each.key}-${data.aws_caller_identity.current.account_id}"

  # Allows `terraform destroy` to delete non-empty buckets during lab cleanup
  force_destroy = true

  tags = merge(local.common_tags, {
    Name        = "${var.project_name}-${each.key}"
    Environment = each.key
  })
}

# Block all public access to S3 so files are only reachable via CloudFront OAC
resource "aws_s3_bucket_public_access_block" "site" {
  for_each = toset(var.environments)

  bucket = aws_s3_bucket.site[each.key].id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# ------------------------------------------------------------------------------
# 2. CloudFront Origin Access Control (OAC)
# ------------------------------------------------------------------------------
resource "aws_cloudfront_origin_access_control" "site" {
  for_each = toset(var.environments)

  name                              = "${var.project_name}-${each.key}-oac"
  description                       = "OAC for ${var.project_name} ${each.key} private S3 origin"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# ------------------------------------------------------------------------------
# 3. CloudFront Distributions (HTTPS edge delivery)
# ------------------------------------------------------------------------------
resource "aws_cloudfront_distribution" "site" {
  for_each = toset(var.environments)

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "${var.project_name} (${each.key}) static website distribution"
  default_root_object = "index.html"

  origin {
    domain_name              = aws_s3_bucket.site[each.key].bucket_regional_domain_name
    origin_id                = "s3-${each.key}"
    origin_access_control_id = aws_cloudfront_origin_access_control.site[each.key].id
  }

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "s3-${each.key}"
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    min_ttl     = 0
    default_ttl = 3600
    max_ttl     = 86400
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # Use custom ACM certificate if provided; otherwise use CloudFront's default *.cloudfront.net cert
  viewer_certificate {
    cloudfront_default_certificate = var.acm_certificate_arn == "" ? true : null
    acm_certificate_arn            = var.acm_certificate_arn != "" ? var.acm_certificate_arn : null
    ssl_support_method             = var.acm_certificate_arn != "" ? "sni-only" : null
    minimum_protocol_version       = var.acm_certificate_arn != "" ? "TLSv1.2_2021" : "TLSv1"
  }

  tags = merge(local.common_tags, {
    Name        = "${var.project_name}-${each.key}-cdn"
    Environment = each.key
  })
}

# ------------------------------------------------------------------------------
# 4. S3 Bucket Policy (Allow read-only access strictly from this CloudFront ARN)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "site_bucket_policy" {
  for_each = toset(var.environments)

  statement {
    sid     = "AllowCloudFrontServicePrincipalReadOnly"
    effect  = "Allow"
    actions = ["s3:GetObject"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    resources = ["${aws_s3_bucket.site[each.key].arn}/*"]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site[each.key].arn]
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  for_each = toset(var.environments)

  bucket = aws_s3_bucket.site[each.key].id
  policy = data.aws_iam_policy_document.site_bucket_policy[each.key].json

  # Ensure Public Access Block is in place before attaching the bucket policy
  depends_on = [aws_s3_bucket_public_access_block.site]
}

