# CI/CD Pipeline Infrastructure for UC11: CodeBuild + CodePipeline (Staging -> Approval -> Prod)

locals {
  create_pipeline = var.github_repository != ""
  create_conn     = local.create_pipeline && var.codestar_connection_arn == ""
  connection_arn  = local.create_conn ? aws_codestarconnections_connection.github[0].arn : var.codestar_connection_arn
}

# ------------------------------------------------------------------------------
# 1. Private S3 Bucket for CodePipeline Artifacts
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "pipeline_artifacts" {
  bucket        = "${var.project_name}-pipeline-artifacts-${data.aws_caller_identity.current.account_id}"
  force_destroy = true

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-pipeline-artifacts"
  })
}

resource "aws_s3_bucket_public_access_block" "pipeline_artifacts" {
  bucket = aws_s3_bucket.pipeline_artifacts.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# ------------------------------------------------------------------------------
# 2. IAM Role & Policy for AWS CodeBuild
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "codebuild_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codebuild" {
  name               = "${var.project_name}-codebuild-role"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "codebuild_permissions" {
  # CloudWatch Logs for build diagnostics
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]
    resources = [
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${var.project_name}-*"
    ]
  }

  # Read/write CodePipeline artifact objects
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:GetBucketAcl",
      "s3:GetBucketLocation",
      "s3:ListBucket"
    ]
    resources = [
      aws_s3_bucket.pipeline_artifacts.arn,
      "${aws_s3_bucket.pipeline_artifacts.arn}/*"
    ]
  }

  # Sync minified site files to staging & prod S3 buckets
  statement {
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:ListBucket"
    ]
    resources = flatten([
      for b in aws_s3_bucket.site : [b.arn, "${b.arn}/*"]
    ])
  }

  # Invalidate staging & prod CloudFront caches after deploy
  statement {
    effect = "Allow"
    actions = [
      "cloudfront:CreateInvalidation",
      "cloudfront:GetInvalidation"
    ]
    resources = [
      for d in aws_cloudfront_distribution.site : d.arn
    ]
  }
}

resource "aws_iam_role_policy" "codebuild" {
  name   = "${var.project_name}-codebuild-policy"
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.codebuild_permissions.json
}

# ------------------------------------------------------------------------------
# 3. CodeBuild Projects (one per environment: staging, prod)
# ------------------------------------------------------------------------------
resource "aws_codebuild_project" "site" {
  for_each = toset(var.environments)

  name          = "${var.project_name}-${each.key}-build"
  description   = "Build, minify, and deploy static site to ${each.key} S3 + CloudFront"
  service_role  = aws_iam_role.codebuild.arn
  build_timeout = 10

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type                = "BUILD_GENERAL1_SMALL"
    image                       = "aws/codebuild/standard:7.0"
    type                        = "LINUX_CONTAINER"
    image_pull_credentials_type = "CODEBUILD"

    environment_variable {
      name  = "ENV_NAME"
      value = each.key
    }

    environment_variable {
      name  = "TARGET_BUCKET"
      value = aws_s3_bucket.site[each.key].bucket
    }

    environment_variable {
      name  = "DISTRIBUTION_ID"
      value = aws_cloudfront_distribution.site[each.key].id
    }
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml"
  }

  tags = merge(local.common_tags, {
    Name        = "${var.project_name}-${each.key}-build"
    Environment = each.key
  })
}

# ------------------------------------------------------------------------------
# 4. GitHub Connection & CodePipeline (created when var.github_repository is set)
# ------------------------------------------------------------------------------
resource "aws_codestarconnections_connection" "github" {
  count = local.create_conn ? 1 : 0

  name          = "${var.project_name}-github"
  provider_type = "GitHub"
  tags          = local.common_tags
}

data "aws_iam_policy_document" "codepipeline_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codepipeline" {
  count = local.create_pipeline ? 1 : 0

  name               = "${var.project_name}-codepipeline-role"
  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "codepipeline_permissions" {
  count = local.create_pipeline ? 1 : 0

  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:GetBucketVersioning",
      "s3:PutObject",
      "s3:PutObjectAcl"
    ]
    resources = [
      aws_s3_bucket.pipeline_artifacts.arn,
      "${aws_s3_bucket.pipeline_artifacts.arn}/*"
    ]
  }

  # Allow CodePipeline to pull source via AWS CodeStar Connections / CodeConnections
  statement {
    effect = "Allow"
    actions = [
      "codestar-connections:UseConnection",
      "codeconnections:UseConnection"
    ]
    resources = [
      "arn:aws:codestar-connections:${var.region}:${data.aws_caller_identity.current.account_id}:connection/*",
      "arn:aws:codeconnections:${var.region}:${data.aws_caller_identity.current.account_id}:connection/*"
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "codebuild:BatchGetBuilds",
      "codebuild:StartBuild"
    ]
    resources = [
      for p in aws_codebuild_project.site : p.arn
    ]
  }
}

resource "aws_iam_role_policy" "codepipeline" {
  count = local.create_pipeline ? 1 : 0

  name   = "${var.project_name}-codepipeline-policy"
  role   = aws_iam_role.codepipeline[0].id
  policy = data.aws_iam_policy_document.codepipeline_permissions[0].json
}

resource "aws_codepipeline" "static_site" {
  count = local.create_pipeline ? 1 : 0

  name           = "${var.project_name}-pipeline"
  role_arn       = aws_iam_role.codepipeline[0].arn
  pipeline_type  = "V2"
  execution_mode = "SUPERSEDED"

  artifact_store {
    location = aws_s3_bucket.pipeline_artifacts.bucket
    type     = "S3"
  }

  stage {
    name = "Source"

    action {
      name             = "GitHub_Source"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source_output"]

      configuration = {
        ConnectionArn        = local.connection_arn
        FullRepositoryId     = var.github_repository
        BranchName           = var.github_branch
        DetectChanges        = "true"
        OutputArtifactFormat = "CODE_ZIP"
      }
    }
  }

  trigger {
    provider_type = "CodeStarSourceConnection"

    git_configuration {
      source_action_name = "GitHub_Source"

      push {
        branches {
          includes = [var.github_branch]
        }
      }
    }
  }

  stage {
    name = "Deploy_Staging"

    action {
      name             = "Build_And_Deploy_Staging"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_output"]
      output_artifacts = ["staging_output"]

      configuration = {
        ProjectName = aws_codebuild_project.site["staging"].name
      }
    }
  }

  stage {
    name = "Approve_Production"

    action {
      name     = "Manual_Approval"
      category = "Approval"
      owner    = "AWS"
      provider = "Manual"
      version  = "1"

      configuration = {
        CustomData = "Verify the Staging CloudFront URL before promoting to Production."
      }
    }
  }

  stage {
    name = "Deploy_Production"

    action {
      name             = "Build_And_Deploy_Prod"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_output"]
      output_artifacts = ["prod_output"]

      configuration = {
        ProjectName = aws_codebuild_project.site["prod"].name
      }
    }
  }

  tags = local.common_tags
}

