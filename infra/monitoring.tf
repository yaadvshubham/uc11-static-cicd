# CloudWatch Monitoring & Formatted SNS Email Alerting for UC11 CI/CD
# Reuses data.aws_caller_identity.current and local.common_tags defined in s3_cloudfront.tf.

locals {
  # ARN for the pre-existing SNS topic "uc11-pipeline-alerts"
  sns_topic_arn     = "arn:aws:sns:${var.region}:${data.aws_caller_identity.current.account_id}:uc11-pipeline-alerts"
  notifier_fn_name  = "${var.project_name}-sns-notifier"
  pipeline_name_str = "${var.project_name}-pipeline"
}

# ------------------------------------------------------------------------------
# 1. CloudWatch Metric Alarm: CodeBuild Failures
# EventBridge captures Alarm State Change -> Lambda -> uc11-pipeline-alerts
# (alarm_actions left empty to avoid duplicate raw CloudWatch JSON emails)
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "build_failures" {
  alarm_name          = "${var.project_name}-build-failures"
  alarm_description   = "Triggers EventBridge alert to uc11-pipeline-alerts when any CodeBuild project fails."
  namespace           = "AWS/CodeBuild"
  metric_name         = "FailedBuilds"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = []

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-build-failures"
  })
}

# ------------------------------------------------------------------------------
# 2. Lambda Package & Execution Role (Least-Privilege SNS + CloudWatch Logs)
# ------------------------------------------------------------------------------
data "archive_file" "sns_notifier" {
  type        = "zip"
  source_file = "${path.module}/lambda_notifier.py"
  output_path = "${path.module}/lambda_notifier.zip"
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "sns_notifier" {
  name               = "${local.notifier_fn_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "sns_notifier_permissions" {
  # Allow writing execution logs only to this function's CloudWatch log group
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]
    resources = [
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.notifier_fn_name}",
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.notifier_fn_name}:*"
    ]
  }

  # Allow publishing formatted alerts strictly to uc11-pipeline-alerts SNS topic
  statement {
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [local.sns_topic_arn]
  }
}

resource "aws_iam_role_policy" "sns_notifier" {
  name   = "${local.notifier_fn_name}-policy"
  role   = aws_iam_role.sns_notifier.id
  policy = data.aws_iam_policy_document.sns_notifier_permissions.json
}

resource "aws_cloudwatch_log_group" "sns_notifier" {
  name              = "/aws/lambda/${local.notifier_fn_name}"
  retention_in_days = 14
  tags              = local.common_tags
}

# ------------------------------------------------------------------------------
# 3. Python 3.12 Lambda Notifier Function
# ------------------------------------------------------------------------------
resource "aws_lambda_function" "sns_notifier" {
  function_name    = local.notifier_fn_name
  description      = "Formats CodePipeline and CloudWatch Alarm events into clean SNS emails."
  role             = aws_iam_role.sns_notifier.arn
  handler          = "lambda_notifier.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.sns_notifier.output_path
  source_code_hash = data.archive_file.sns_notifier.output_base64sha256
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      SNS_TOPIC_ARN = local.sns_topic_arn
      PROJECT_NAME  = var.project_name
      PIPELINE_NAME = local.pipeline_name_str
      STAGING_URL   = try("https://${aws_cloudfront_distribution.site["staging"].domain_name}", "")
      PROD_URL      = try("https://${aws_cloudfront_distribution.site["prod"].domain_name}", "")
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.sns_notifier,
    aws_iam_role_policy.sns_notifier
  ]

  tags = merge(local.common_tags, {
    Name = local.notifier_fn_name
  })
}

# ------------------------------------------------------------------------------
# 4. EventBridge Rule: CodePipeline Lifecycle, Manual Approval & Build Alarms
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "pipeline_and_alarm_events" {
  name        = "${var.project_name}-pipeline-events"
  description = "Routes UC11 CodePipeline runs, Approve_Production gate, and build alarm states to SNS notifier Lambda."

  event_pattern = jsonencode({
    "$or" = [
      {
        "source"      = ["aws.codepipeline"]
        "detail-type" = ["CodePipeline Pipeline Execution State Change"]
        "detail" = {
          "pipeline" = [local.pipeline_name_str]
          "state"    = ["STARTED", "SUCCEEDED", "FAILED", "SUPERSEDED"]
        }
      },
      {
        "source"      = ["aws.codepipeline"]
        "detail-type" = ["CodePipeline Action Execution State Change"]
        "detail" = {
          "pipeline" = [local.pipeline_name_str]
          "stage"    = ["Approve_Production"]
          "state"    = ["STARTED", "SUCCEEDED", "FAILED"]
        }
      },
      {
        "source"      = ["aws.cloudwatch"]
        "detail-type" = ["CloudWatch Alarm State Change"]
        "detail" = {
          "alarmName" = [aws_cloudwatch_metric_alarm.build_failures.alarm_name]
          "state" = {
            "value" = ["ALARM"]
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "sns_notifier" {
  rule      = aws_cloudwatch_event_rule.pipeline_and_alarm_events.name
  target_id = "${var.project_name}-sns-notifier"
  arn       = aws_lambda_function.sns_notifier.arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sns_notifier.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.pipeline_and_alarm_events.arn
}
