# CloudWatch Monitoring & Alerting for UC11 CI/CD Builds
# Reuses data.aws_caller_identity.current and local.common_tags defined in s3_cloudfront.tf.

locals {
  # Build the ARN for the pre-existing SNS topic "uc11-pipeline-alerts"
  sns_topic_arn = "arn:aws:sns:${var.region}:${data.aws_caller_identity.current.account_id}:uc11-pipeline-alerts"
}

# ------------------------------------------------------------------------------
# CloudWatch Metric Alarm: CodeBuild Failures
# Triggers whenever any CodeBuild project records >= 1 failed build in 5 minutes
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "build_failures" {
  alarm_name          = "${var.project_name}-build-failures"
  alarm_description   = "Notifies uc11-pipeline-alerts when any AWS CodeBuild project build fails."
  namespace           = "AWS/CodeBuild"
  metric_name         = "FailedBuilds"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [local.sns_topic_arn]

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-build-failures"
  })
}

