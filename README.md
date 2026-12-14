# DevOps End Sem Project — UC11: Static Website CI/CD

Multi-environment static website hosting and automated CI/CD pipeline on AWS using **Terraform**, **private Amazon S3 buckets**, **Amazon CloudFront with Origin Access Control (OAC)**, **AWS CodeBuild**, **AWS CodePipeline**, and **CloudWatch + SNS monitoring**.

## Team Details & Contributors
- **Course**: IT317E — DevOps End Sem Project (UC11)
- **Shubham Yadav** (`yaadvshubham`) | Roll No: `2400290130166` | IT-C | 3rd Year --- infrastructure and terraform 
- **Riya Govind Rao** ([Riya364](https://github.com/Riya364)) | Roll No: `2400290130145` | IT-C | 3rd Year — frontend, monitoring & documentation

- {demo change for test  by riya }

---

## Architecture

![UC11 Architecture](architecture.png)

> Editable diagram sources: [architecture.drawio](architecture.drawio) | [architecture.mmd](architecture.mmd)

### Core Components

1. **Private S3 Origins + CloudFront OAC + HTTPS (`infra/s3_cloudfront.tf`)**
   - Provisions separate private Amazon S3 buckets for `staging` and `prod` (`${project_name}-${env}-${account_id}`) in `us-east-1` with **Block Public Access** fully enabled (`block_public_acls`, `ignore_public_acls`, `block_public_policy`, `restrict_public_buckets = true`).
   - Attaches **CloudFront Origin Access Control (OAC)** (`signing_behavior = "always"`, `signing_protocol = "sigv4"`) and restricts each S3 bucket policy to `s3:GetObject` from `cloudfront.amazonaws.com` only when `AWS:SourceArn` matches that environment's CloudFront distribution ARN.
   - Enforces HTTPS (`viewer_protocol_policy = "redirect-to-https"`) with `default_root_object = "index.html"` and optional custom ACM certificate support (`var.acm_certificate_arn`).

2. **4-Stage AWS CodePipeline V2 (`infra/cicd.tf`)**
   - **Stage 1 — `Source`**: Connects to GitHub (`yaadvshubham/uc11-static-cicd`, `main` branch) via `aws_codestarconnections_connection` (`CodeStarSourceConnection`, `DetectChanges = "true"`, `OutputArtifactFormat = "CODE_ZIP"`) with a V2 push trigger on `main`, storing `source_output` in a private artifacts S3 bucket.
   - **Stage 2 — `Deploy_Staging`**: Triggers the `staging` CodeBuild project (`ENV_NAME=staging`) to build, minify, and deploy to the Staging S3 bucket and CloudFront distribution.
   - **Stage 3 — `Approve_Production`**: Enforces a **Manual Approval** gate so the team can verify the live Staging URL before any changes reach Production.
   - **Stage 4 — `Deploy_Production`**: Triggers the `prod` CodeBuild project (`ENV_NAME=prod`) using `source_output` to build, minify, and deploy to Production.

3. **Build, Minification & Cache Invalidation (`buildspec.yml`)**
   - **`install`**: Uses Node.js 20 and installs `html-minifier-terser`, `clean-css-cli`, and `terser`.
   - **`pre_build`**: Copies `site/*` into `dist/` and replaces `__ENV_NAME__` in `dist/index.html` using `$ENV_NAME` (defaulting to `staging`).
   - **`build`**: Minifies `dist/index.html`, `dist/styles.css`, and `dist/app.js`.
   - **`post_build`**: Runs `aws s3 sync dist/ "s3://$TARGET_BUCKET" --delete` (removing stale files) and invalidates edge caches via `aws cloudfront create-invalidation --distribution-id "$DISTRIBUTION_ID" --paths "/*"`.

4. **Monitoring & Professional SNS Email Notifications (`infra/monitoring.tf` + `infra/lambda_notifier.py`)**
   - **CloudWatch Metric Alarm (`uc11-build-failure-alarm` / `uc11-dept-portal-build-failures`)**: Monitors `AWS/CodeBuild` metric `FailedBuilds` (`Sum`, `period = 300s`, `evaluation_periods = 1`, `threshold = 1`, `treat_missing_data = "notBreaching"`).
   - **EventBridge + Python 3.12 Lambda (`uc11-dept-portal-sns-notifier`)**: Captures `CodePipeline Pipeline Execution State Change` (`STARTED`, `SUCCEEDED`, `FAILED`, `SUPERSEDED`), `Approve_Production` action events (`STARTED`, `SUCCEEDED`, `FAILED`), and `CloudWatch Alarm State Change` (`ALARM`), formatting them into clean, human-readable emails (with IST & UTC timestamps, execution ID, Staging/Prod CloudFront URLs, AWS Console link, and next steps) instead of raw JSON.
   - **SNS Topic (`uc11-pipeline-alerts`)**: Receives formatted notifications from the Lambda notifier (scoped via least-privilege `sns:Publish`) and delivers them to subscribed team emails.

---

## AWS Well-Architected Framework Alignment

| Pillar | Implementation in UC11 |
| :--- | :--- |
| **Security** | All S3 buckets block public access completely; CloudFront OAC (SigV4) + `AWS:SourceArn` bucket policies prevent direct bucket access; `redirect-to-https` enforces encryption in transit; CodeBuild and CodePipeline use least-privilege IAM roles with zero hardcoded AWS credentials (`.gitignore` excludes `.terraform/`, `*.tfstate*`, `.env`). |
| **Reliability** | Separate `staging` and `prod` environments isolate pre-release testing; the `Approve_Production` manual gate prevents faulty builds from reaching end users; CloudWatch Alarm (`uc11-build-failure-alarm`) + SNS (`uc11-pipeline-alerts`) surface build failures quickly; Terraform IaC guarantees reproducible provisioning. |
| **Performance Efficiency** | CloudFront serves static assets from global edge locations with compression (`compress = true`) and IPv6 enabled; `buildspec.yml` minifies HTML, CSS, and JS to minimize payload size; targeted `/*` invalidations propagate updates rapidly after `s3 sync --delete`. |
| **Cost Optimization** | 100% serverless architecture with zero idle compute (no EC2, ECS, NAT Gateway, or ALB); pay-per-use S3 storage, CloudFront bandwidth, and `BUILD_GENERAL1_SMALL` CodeBuild minutes fit comfortably within AWS Free Tier / student credits; `force_destroy = true` simplifies full teardown. |

---

## Project Structure

```text
uc11-static-cicd/
├── site/
│   ├── index.html          # Static page with __ENV_NAME__ badge & team details
│   ├── styles.css          # Responsive dark UI & staging/prod badge themes
│   └── app.js              # Interactive "Check Deployment Status" script
├── infra/
│   ├── providers.tf        # Terraform & AWS provider configuration (us-east-1)
│   ├── variables.tf        # Project, region, environments & GitHub variables
│   ├── s3_cloudfront.tf    # Private S3 buckets, OAC, CloudFront & bucket policies
│   ├── cicd.tf             # Artifacts S3, IAM roles, CodeBuild & CodePipeline
│   ├── monitoring.tf       # CloudWatch alarm, EventBridge rule & Lambda SNS notifier
│   ├── lambda_notifier.py  # Python 3.12 formatter for clean SNS pipeline/approval emails
│   └── outputs.tf          # S3 bucket names, CloudFront IDs/URLs & CI/CD outputs
├── buildspec.yml           # CodeBuild instructions (inject env, minify, sync, invalidate)
├── architecture.mmd        # Mermaid architecture diagram source
├── architecture.drawio     # Draw.io XML architecture diagram source
├── architecture.png        # Exported architecture diagram image
├── .gitignore              # Ignores .terraform/, *.tfstate, *.tfstate.*, .env
└── README.md               # Project documentation, setup, and cleanup guide
```

---

## Prerequisites

Verify required CLI tools and confirm you are authenticated as an IAM user (not the AWS root account):

```powershell
git --version
terraform -version
aws --version
aws sts get-caller-identity
```

---

## Setup & Deployment

### 1. Initialize and Provision Core Infrastructure
```powershell
terraform -chdir=infra init
terraform -chdir=infra plan
terraform -chdir=infra apply
```

### 2. Enable the 4-Stage GitHub CodePipeline
Ensure the pre-existing SNS topic `uc11-pipeline-alerts` exists in `us-east-1` (if you want email alerts, subscribe your email to it), then apply with your GitHub repository:

```powershell
terraform -chdir=infra apply -var="github_repository=yaadvshubham/uc11-static-cicd"
```

After `apply` completes:
1. Open **AWS Console → Developer Tools → Settings → Connections**.
2. Select `uc11-dept-portal-github` (status `Pending`) and click **Update pending connection** to complete GitHub OAuth authorization once.
3. Push to `main` (or click **Release change** in CodePipeline):
   - **Deploy_Staging** runs and updates `staging_cloudfront_url`.
   - Review the Staging site, then approve **Approve_Production** in the CodePipeline console.
   - **Deploy_Production** runs and updates `prod_cloudfront_url`.

---

## Verification

1. Display Terraform outputs:
   ```powershell
   terraform -chdir=infra output
   ```
2. Open `staging_cloudfront_url` and `prod_cloudfront_url` in a browser:
   - Verify HTTPS is active and the **Active Environment** badge displays `STAGING` vs `PROD`.
   - Click **Check Deployment Status** and confirm it outputs `LIVE & HEALTHY` with the matching environment and host.
3. Confirm direct S3 object URLs return `AccessDenied`, proving S3 buckets remain private behind CloudFront OAC.

---

## Cost Awareness & Cleanup

- **Cost Awareness**: This project uses serverless AWS services (S3, CloudFront, CodeBuild, CodePipeline, CloudWatch, SNS) designed to stay within AWS Free Tier / student credit limits during short demos. Remember that active CodePipelines and stored artifacts/distributions can incur small monthly charges if left running indefinitely.
- **Teardown After Demo/Evaluation**: Because `force_destroy = true` is configured on the S3 buckets, a single command cleanly removes all Terraform-managed resources:

```powershell
terraform -chdir=infra destroy
```

If you deployed with `github_repository` set, include the variable during destroy:

```powershell
terraform -chdir=infra destroy -var="github_repository=yaadvshubham/uc11-static-cicd"
```

Verify cleanup is complete:

```powershell
aws s3 ls
aws cloudfront list-distributions --query "DistributionList.Items[].{Id:Id,Comment:Comment,Status:Status}" --output table
```
