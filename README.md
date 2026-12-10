# DevOps End Sem Project — UC11: Static Website CI/CD

Multi-environment static website hosting and automated CI/CD pipeline on AWS using **Terraform**, **private Amazon S3 buckets**, **Amazon CloudFront with Origin Access Control (OAC)**, **AWS CodeBuild**, and **AWS CodePipeline**.

## Team Members
- **Shubham Yadav** | Roll No: `2400290130166` | IT-C | 3rd Year
- **Riya Govind Rao** | Roll No: `2400290130145` | IT-C | 3rd Year

---

## Architecture Overview

```text
GitHub (main)
   │
   ▼  (CodeStarSourceConnection)
AWS CodePipeline
   ├──► Stage 1: Source
   ├──► Stage 2: Deploy_Staging ──► CodeBuild (ENV_NAME=staging)
   │                                  ├─ Replace __ENV_NAME__ -> staging
   │                                  ├─ Minify HTML/CSS/JS into dist/
   │                                  ├─ aws s3 sync dist/ -> Staging S3 (Private)
   │                                  └─ CloudFront Invalidation (/*)
   ├──► Stage 3: Approve_Production (Manual Approval Gate)
   └──► Stage 4: Deploy_Production ─► CodeBuild (ENV_NAME=prod)
                                      ├─ Replace __ENV_NAME__ -> prod
                                      ├─ Minify HTML/CSS/JS into dist/
                                      ├─ aws s3 sync dist/ -> Prod S3 (Private)
                                      └─ CloudFront Invalidation (/*)

End User ──HTTPS──► CloudFront Distribution ──OAC (SigV4)──► Private S3 Bucket
```

### Security Highlights
- **Private S3 Origins**: All S3 buckets (`staging`, `prod`, and `pipeline-artifacts`) have `BlockPublicAcls`, `IgnorePublicAcls`, `BlockPublicPolicy`, and `RestrictPublicBuckets` enabled.
- **Origin Access Control (OAC)**: S3 bucket policies allow `s3:GetObject` exclusively from `cloudfront.amazonaws.com` when `AWS:SourceArn` matches that environment's CloudFront distribution ARN.
- **HTTPS Enforcement**: CloudFront uses `redirect-to-https`.
- **No Hardcoded Credentials**: Terraform and CodeBuild rely on IAM roles and local AWS CLI profiles; `.gitignore` blocks `.terraform/`, `*.tfstate`, `*.tfstate.*`, and `.env`.

---

## Project Structure

```text
uc11-static-cicd/
├── site/
│   ├── index.html          # Static page with __ENV_NAME__ placeholder & team details
│   ├── styles.css          # Responsive styling with staging/prod badge themes
│   └── app.js              # Interactive deployment status check button
├── infra/
│   ├── providers.tf        # Terraform & AWS provider configuration
│   ├── variables.tf        # Project, region, environment, and GitHub variables
│   ├── s3_cloudfront.tf    # Per-environment S3 buckets, OAC, CloudFront & policies
│   ├── cicd.tf             # Artifacts S3, IAM roles, CodeBuild & CodePipeline
│   └── outputs.tf          # S3 buckets, CloudFront IDs/URLs & CI/CD outputs
├── buildspec.yml           # CodeBuild steps: inject ENV_NAME, minify, sync, invalidate
├── .gitignore              # Ignores .terraform/, *.tfstate, *.tfstate.*, .env
└── README.md               # Architecture, setup, verification, and cleanup guide
```

---

## Prerequisites

Verify local tools and AWS IAM identity (never use the root account):

```powershell
git --version
terraform -version
aws --version
aws sts get-caller-identity
```

---

## Setup & Deployment

### 1. Provision S3, CloudFront, and CodeBuild
From the project root:

```powershell
terraform -chdir=infra init
terraform -chdir=infra plan
terraform -chdir=infra apply
```

### 2. Provision Full GitHub-Triggered CodePipeline (Optional / Recommended)
Push this repository to GitHub (without `.terraform/` or `*.tfstate`), then apply with your GitHub `owner/repo`:

```powershell
terraform -chdir=infra apply -var="github_repository=YOUR_GITHUB_USER/uc11-static-cicd"
```

After `apply` completes:
1. Open **AWS Console → Developer Tools → Settings → Connections**.
2. Locate the newly created `uc11-dept-portal-github` connection (status `Pending`).
3. Click **Update pending connection** and complete the GitHub OAuth authorization once.
4. Push a commit to `main` (or click **Release change** in CodePipeline) to run:
   - **Deploy_Staging** → Verify `staging_cloudfront_url`
   - **Approve_Production** → Approve in CodePipeline Console
   - **Deploy_Production** → Verify `prod_cloudfront_url`

### 3. Quick Manual Sync Test (Without Waiting for GitHub)
To test S3 + CloudFront directly after `terraform apply`:

```powershell
$stagingBucket = terraform -chdir=infra output -raw staging_s3_bucket
$stagingDistId = terraform -chdir=infra output -raw staging_cloudfront_distribution_id

aws s3 sync site/ "s3://$stagingBucket" --delete
aws cloudfront create-invalidation --distribution-id $stagingDistId --paths "/*"
```

---

## Verification

1. Retrieve outputs:
   ```powershell
   terraform -chdir=infra output
   ```
2. Open `staging_cloudfront_url` and `prod_cloudfront_url` in your browser:
   - Confirm HTTPS loads cleanly.
   - Confirm the **Active Environment** badge displays `STAGING` on staging and `PROD` on prod.
   - Click **Check Deployment Status** and confirm it reports `LIVE & HEALTHY`.
3. Confirm direct S3 URLs return `AccessDenied` (proving S3 remains private behind OAC).

---

## Cleanup (Avoid Ongoing AWS Charges)

Destroy all provisioned AWS resources after your demo/evaluation:

```powershell
terraform -chdir=infra destroy
```

Verify no buckets or distributions remain:

```powershell
aws s3 ls
aws cloudfront list-distributions --query "DistributionList.Items[].{Id:Id,Comment:Comment,Status:Status}" --output table
```

