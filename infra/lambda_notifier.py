"""AWS Lambda handler that formats UC11 CI/CD EventBridge events into readable SNS emails."""

import json
import os
from datetime import datetime, timedelta, timezone

import boto3

sns_client = boto3.client("sns")

IST_OFFSET = timedelta(hours=5, minutes=30)
IST_TZ = timezone(IST_OFFSET, name="IST")


def _format_timestamps(raw_time: str | None) -> tuple[str, str]:
    """Return (IST timestamp, UTC timestamp) strings from an ISO-8601 event time."""
    if raw_time:
        try:
            dt_utc = datetime.fromisoformat(raw_time.replace("Z", "+00:00")).astimezone(timezone.utc)
        except ValueError:
            dt_utc = datetime.now(timezone.utc)
    else:
        dt_utc = datetime.now(timezone.utc)

    dt_ist = dt_utc.astimezone(IST_TZ)
    return (
        dt_ist.strftime("%Y-%m-%d %H:%M:%S IST"),
        dt_utc.strftime("%Y-%m-%d %H:%M:%S UTC"),
    )


def _pipeline_console_url(region: str, pipeline_name: str, execution_id: str | None = None) -> str:
    """Build a direct AWS CodePipeline console URL."""
    base = f"https://{region}.console.aws.amazon.com/codesuite/codepipeline/pipelines/{pipeline_name}"
    if execution_id and execution_id != "N/A":
        return f"{base}/executions/{execution_id}/timeline?region={region}"
    return f"{base}/view?region={region}"


def _build_message(event: dict) -> tuple[str, str]:
    """Format an EventBridge event into a (subject, body) tuple."""
    project_name = os.environ.get("PROJECT_NAME", "uc11-dept-portal")
    default_pipeline = os.environ.get("PIPELINE_NAME", f"{project_name}-pipeline")
    staging_url = os.environ.get("STAGING_URL", "N/A")
    prod_url = os.environ.get("PROD_URL", "N/A")
    region = event.get("region") or os.environ.get("AWS_REGION", "us-east-1")

    detail_type = event.get("detail-type", "AWS Event")
    detail = event.get("detail", {}) or {}
    ist_time, utc_time = _format_timestamps(event.get("time"))

    pipeline_name = detail.get("pipeline", default_pipeline)
    execution_id = detail.get("execution-id", "N/A")
    console_url = _pipeline_console_url(region, pipeline_name, execution_id)

    stage_action = "Pipeline Lifecycle"
    state = detail.get("state", "UNKNOWN")
    next_steps = "Review the pipeline execution timeline in the AWS Console."

    if detail_type == "CodePipeline Pipeline Execution State Change":
        state_upper = str(state).upper()
        if state_upper == "STARTED":
            subject = f"[UC11 CI/CD] Pipeline Started — {pipeline_name}"
            stage_action = "Pipeline Execution (Source -> Deploy_Staging)"
            next_steps = (
                "1. CodePipeline has pulled the latest commit from GitHub (main).\n"
                "2. Staging will deploy automatically via CodeBuild.\n"
                "3. Watch for the Approve_Production email once Staging succeeds."
            )
        elif state_upper == "SUCCEEDED":
            subject = f"[UC11 CI/CD] Deployment Succeeded — {pipeline_name}"
            stage_action = "Full Pipeline Completed (Staging & Production)"
            next_steps = (
                f"1. Open Production URL ({prod_url}) and click 'Check Deployment Status'.\n"
                f"2. Confirm Staging URL ({staging_url}) is also healthy."
            )
        elif state_upper == "FAILED":
            subject = f"[UC11 CI/CD] Alert: Pipeline / Build Failed — {pipeline_name}"
            stage_action = "Pipeline Execution Failed"
            next_steps = (
                "1. Open the AWS CodePipeline Console link below to locate the failed stage.\n"
                "2. Inspect the CodeBuild logs in CloudWatch for the root cause."
            )
        elif state_upper == "SUPERSEDED":
            subject = f"[UC11 CI/CD] Pipeline Superseded — {pipeline_name}"
            stage_action = "Pipeline Execution Superseded by Newer Run"
            next_steps = "A newer commit started another execution. Monitor the latest run in AWS Console."
        else:
            subject = f"[UC11 CI/CD] Pipeline {state_upper} — {pipeline_name}"

    elif detail_type == "CodePipeline Action Execution State Change":
        stage = detail.get("stage", "Approve_Production")
        action = detail.get("action", "Manual_Approval")
        stage_action = f"{stage} / {action}"
        state_upper = str(state).upper()

        if state_upper == "STARTED":
            subject = "[UC11 CI/CD] Action Required: Approve Production Deployment"
            next_steps = (
                f"1. Verify the Staging website first: {staging_url}\n"
                "2. Open the AWS CodePipeline Console link below.\n"
                f"3. Click 'Review' on '{stage}' -> '{action}' and choose Approve or Reject."
            )
        elif state_upper == "SUCCEEDED":
            subject = "[UC11 CI/CD] Production Approval Granted — Deploying to Prod"
            next_steps = (
                "1. Manual approval was granted; CodeBuild is deploying to Production.\n"
                f"2. Verify Production after completion: {prod_url}"
            )
        else:
            subject = f"[UC11 CI/CD] Alert: Approval Stage {state_upper} — {pipeline_name}"
            next_steps = (
                "1. Production promotion was rejected or failed at the approval gate.\n"
                "2. Check the AWS Console link below for reviewer comments or details."
            )

    elif detail_type == "CloudWatch Alarm State Change":
        alarm_name = detail.get("alarmName", f"{project_name}-build-failures")
        alarm_state = detail.get("state", {}) or {}
        state = alarm_state.get("value", "ALARM")
        reason = alarm_state.get("reason", "FailedBuilds threshold breached.")
        stage_action = f"CloudWatch Alarm: {alarm_name}"
        subject = f"[UC11 CI/CD] Alert: Pipeline / Build Failed — {alarm_name}"
        next_steps = (
            f"Alarm Reason: {reason}\n"
            "1. Open AWS CodeBuild build history in the Console to inspect failed build logs.\n"
            "2. Fix the build/test issue and push a new commit to main."
        )

    else:
        subject = f"[UC11 CI/CD] Notification — {detail_type}"

    body = (
        "UC11 Static Website CI/CD — Pipeline Notification\n"
        "==================================================\n"
        f"Project Name   : {project_name}\n"
        f"Pipeline Name  : {pipeline_name}\n"
        f"Execution ID   : {execution_id}\n"
        f"Stage / Action : {stage_action}\n"
        f"State          : {state}\n"
        f"Timestamp (IST): {ist_time}\n"
        f"Timestamp (UTC): {utc_time}\n"
        "\n"
        "Environment URLs\n"
        "----------------\n"
        f"Staging URL    : {staging_url}\n"
        f"Production URL : {prod_url}\n"
        "\n"
        "AWS Console\n"
        "-----------\n"
        f"Pipeline Link  : {console_url}\n"
        "\n"
        "Next Steps\n"
        "----------\n"
        f"{next_steps}\n"
    )

    # AWS SNS requires Subject <= 100 characters
    return subject[:100], body


def lambda_handler(event: dict, context) -> dict:
    """Entry point invoked by EventBridge to publish formatted alerts to SNS."""
    topic_arn = os.environ["SNS_TOPIC_ARN"]
    subject, message = _build_message(event or {})

    response = sns_client.publish(
        TopicArn=topic_arn,
        Subject=subject,
        Message=message,
    )

    return {
        "statusCode": 200,
        "messageId": response.get("MessageId"),
        "subject": subject,
    }
