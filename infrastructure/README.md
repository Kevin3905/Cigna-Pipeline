# 🏗️ Infrastructure as Code - Freight Direct

Complete infrastructure automation with Terraform, GitHub Actions CI/CD, and comprehensive VPC migration tooling.

---

## 📋 Table of Contents

- [Quick Start](#-quick-start)
- [Architecture](#-architecture)
- [GitHub Actions Workflows](#-github-actions-workflows)
- [VPC Migration](#-vpc-migration)
- [Scripts & Automation](#-scripts--automation)
- [Security](#-security)
- [Troubleshooting](#-troubleshooting)

---

## 🚀 Quick Start

### Prerequisites

- AWS Account with admin access
- GitHub repository
- Terraform >= 1.6.0
- AWS CLI configured
- jq installed

### Initial Setup

```bash
# 1. Configure AWS OIDC for GitHub Actions
cd infrastructure/terraform
terraform init
terraform apply -target=module.github_oidc

# 2. Create S3 backend bucket
aws s3 mb s3://freight-direct-terraform-state
aws s3api put-bucket-versioning \
  --bucket freight-direct-terraform-state \
  --versioning-configuration Status=Enabled

# 3. Create DynamoDB lock table
aws dynamodb create-table \
  --table-name freight-direct-terraform-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST

# 4. Configure GitHub Secrets
# Repository → Settings → Secrets → Actions
AWS_ROLE_DEV=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Dev
AWS_ROLE_STAGING=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Staging
AWS_ROLE_PROD=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Prod
TERRAFORM_BACKUP_BUCKET=terraform-state-backups

# 5. Deploy infrastructure
terraform init -backend-config="environments/dev/backend.hcl"
terraform plan -var-file="environments/dev/terraform.tfvars"
terraform apply
```

---

## 🏛️ Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     GitHub Repository                       │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  📁 .github/workflows/          (CI/CD Pipelines)          │
│     ├── terraform-plan.yml      ← Pull Request checks      │
│     ├── terraform-apply.yml     ← Deployment workflow      │
│     └── vpc-migration.yml       ← Migration automation     │
│                                                             │
│  📁 infrastructure/                                         │
│     ├── terraform/              (Infrastructure Code)      │
│     │   ├── main.tf                                        │
│     │   ├── variables.tf                                   │
│     │   ├── outputs.tf                                     │
│     │   └── environments/                                  │
│     │       ├── dev/                                       │
│     │       ├── staging/                                   │
│     │       └── prod/                                      │
│     │                                                       │
│     └── scripts/                (Automation Scripts)       │
│         ├── backup-state.sh                                │
│         ├── rollback.sh                                    │
│         ├── regression-tests.sh                            │
│         └── analyze-plan.sh                                │
│                                                             │
└─────────────────────────────────────────────────────────────┘
                           │
                           │ OIDC Authentication
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                         AWS Account                         │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  🌐 VPC (Multi-AZ)                                          │
│     ├── Public Subnets (2+)                                 │
│     ├── Private Subnets (2+)                                │
│     ├── Internet Gateway                                    │
│     ├── Route Tables                                        │
│     └── Security Groups                                     │
│                                                             │
│  💾 S3 (State Storage)                                      │
│     ├── terraform-state (main)                              │
│     └── terraform-state-backups (backups)                   │
│                                                             │
│  🔒 DynamoDB (State Locking)                                │
│     └── terraform-locks                                     │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

---

## 🔄 GitHub Actions Workflows

### 1. Terraform Plan (`terraform-plan.yml`)

**Triggered on:** Pull Requests touching infrastructure

**Features:**
- ✅ Multi-environment matrix execution
- ✅ Security scanning (Checkov, tfsec)
- ✅ Destructive change detection
- ✅ PR comments with plan output
- ✅ Artifact upload for apply

**Usage:**
```bash
# Automatic on PR
git checkout -b feature/update-vpc
# Make changes to infrastructure/terraform/
git commit -m "Update VPC configuration"
git push
# Creates PR → Triggers workflow
```

---

### 2. Terraform Apply (`terraform-apply.yml`)

**Triggered on:** Manual workflow dispatch

**Features:**
- ✅ Environment protection rules
- ✅ Manual approval gates
- ✅ Automated state backup
- ✅ Post-apply validation
- ✅ Automatic rollback on failure

**Usage:**
```bash
# Via GitHub UI
Actions → Terraform Apply → Run workflow
  - Environment: dev
  - Auto approve: false

# Via GitHub CLI
gh workflow run terraform-apply.yml \
  -f environment=dev \
  -f auto_approve=false
```

**Approval Flow:**
```
Trigger → Pre-checks → 👤 Manual Approval → Apply → Validate → Report
```

---

### 3. VPC Migration (`vpc-migration.yml`)

**Triggered on:** Manual workflow dispatch

**Features:**
- ✅ NAT Gateway detection
- ✅ Pre-migration validation
- ✅ Dry-run mode
- ✅ State backup before migration
- ✅ Post-migration regression tests
- ✅ Automated rollback on failure

**Usage:**
```bash
# Dry Run (recommended first)
Actions → VPC Migration → Run workflow
  - Environment: test
  - Dry Run: true
  - Skip NAT check: false

# Real Migration
Actions → VPC Migration → Run workflow
  - Environment: dev
  - Dry Run: false
  - Skip NAT check: false
```

**See:** [VPC_MIGRATION_GUIDE.md](./VPC_MIGRATION_GUIDE.md) for complete instructions

---

## 🔄 VPC Migration

### Overview

Migrate from old Golden VPC module to new version with zero downtime.

### ⚠️ Critical Limitations

| Limitation | Impact | Workaround |
|------------|--------|------------|
| **NAT Gateways** | ❌ Not supported | [Manual migration](#manual-nat-gateway-migration) |
| **One-time run** | ⚠️ Script modifies state | Never run twice |
| **Review required** | 🔍 Manual verification needed | Analyze every output |

### Migration Sequence

```
1. Test Environment (Dry Run)
   ↓
2. Development (First Real Migration)
   ↓ Wait 48 hours
3. Staging (Pre-Production Validation)
   ↓ Wait 1 week
4. Production (Final Migration)
```

### Quick Migration

```bash
# 1. Check for NAT Gateways
./infrastructure/scripts/check-nat-gateways.sh dev

# 2. Backup state
./infrastructure/scripts/backup-state.sh dev migration-pre

# 3. Run migration via GitHub Actions
# Actions → VPC Migration → Run workflow

# 4. Validate post-migration
./infrastructure/scripts/regression-tests.sh dev
```

**Full Guide:** [VPC_MIGRATION_GUIDE.md](./VPC_MIGRATION_GUIDE.md)

---

## 🛠️ Scripts & Automation

### State Management

#### Backup State
```bash
./infrastructure/scripts/backup-state.sh <environment> [backup-type]

# Examples:
./infrastructure/scripts/backup-state.sh dev regular
./infrastructure/scripts/backup-state.sh prod migration-pre
```

**Output:**
- Uploads state to S3: `s3://backups/<env>/<type>/terraform.tfstate.backup-<timestamp>`
- Creates metadata JSON
- Validates backup integrity

#### Rollback
```bash
./infrastructure/scripts/rollback.sh <environment> [backup-id]

# Examples:
./infrastructure/scripts/rollback.sh dev
./infrastructure/scripts/rollback.sh prod dev/migration-before/terraform.tfstate.backup-20240115
```

**Actions:**
1. Creates pre-rollback snapshot
2. Downloads specified backup
3. Validates backup integrity
4. Restores Terraform state
5. Reverts code changes
6. Runs verification
7. Generates rollback report

---

### Validation & Testing

#### Regression Tests
```bash
./infrastructure/scripts/regression-tests.sh <environment>
```

**Tests:**
- ✅ VPC existence and configuration
- ✅ Subnet configuration (public/private)
- ✅ Internet Gateway status
- ✅ Route table configuration
- ✅ Security groups
- ✅ NAT Gateway detection
- ✅ Network connectivity
- ✅ VPC endpoints
- ✅ CIDR overlap check
- ✅ Resource tagging

#### Plan Analysis
```bash
terraform plan -out=tfplan.binary
terraform show -json tfplan.binary > tfplan.json
./infrastructure/scripts/analyze-plan.sh tfplan.json
```

**Detects:**
- ❌ Critical resource deletions (VPC, subnets, SGs)
- ⚠️ Resource replacements
- 📊 Change summary (create, update, delete counts)

#### Post-Apply Validation
```bash
./infrastructure/scripts/post-apply-validation.sh <environment>
```

**Checks:**
- State consistency (no drift)
- No tainted resources
- Outputs accessible
- AWS resources healthy

---

## 🔒 Security

### OIDC Authentication (No Stored Credentials!)

```yaml
# GitHub Actions uses OIDC - no long-lived credentials
- name: Configure AWS Credentials
  uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: arn:aws:iam::ACCOUNT:role/GitHubActionsRole
    aws-region: us-east-1
```

**Benefits:**
- ✅ No AWS keys in GitHub Secrets
- ✅ Automatic token rotation
- ✅ Audit trail in CloudTrail
- ✅ Fine-grained permissions per workflow

### IAM Role Example

```hcl
resource "aws_iam_role" "github_actions" {
  name = "GitHubActionsRole"
  
  assume_role_policy = jsonencode({
    Statement = [{
      Action = "sts:AssumeRoleWithWebIdentity"
      Principal = {
        Federated = "arn:aws:iam::ACCOUNT:oidc-provider/token.actions.githubusercontent.com"
      }
      Condition = {
        StringLike = {
          "token.actions.githubusercontent.com:sub" = "repo:ORG/REPO:*"
        }
      }
    }]
  })
}
```

### State Encryption

```hcl
# S3 backend with encryption
terraform {
  backend "s3" {
    bucket         = "terraform-state"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true  # ← AES-256 encryption
    dynamodb_table = "terraform-locks"
  }
}
```

### Secrets Management

```bash
# GitHub Secrets (encrypted at rest)
AWS_ROLE_DEV          # IAM Role ARN
AWS_ROLE_STAGING      # IAM Role ARN
AWS_ROLE_PROD         # IAM Role ARN
TERRAFORM_BACKUP_BUCKET  # S3 bucket for backups
```

---

## 🐛 Troubleshooting

### Common Issues

#### Issue: "Access Denied" in GitHub Actions

**Solution:**
```bash
# 1. Verify OIDC provider exists
aws iam list-open-id-connect-providers

# 2. Check IAM role trust policy
aws iam get-role --role-name GitHubActionsRole

# 3. Verify GitHub secret is correct
# GitHub → Settings → Secrets → AWS_ROLE_DEV
```

#### Issue: State Lock Error

**Symptoms:**
```
Error: Error acquiring the state lock
```

**Solution:**
```bash
# Find lock ID
aws dynamodb scan --table-name terraform-locks

# Force unlock (DANGEROUS - ensure no other process running)
terraform force-unlock <lock-id>
```

#### Issue: Plan Shows Unexpected Changes

**Solution:**
```bash
# 1. Check for manual changes
aws ec2 describe-vpcs --vpc-ids vpc-xxx

# 2. Refresh state
terraform refresh

# 3. Import drifted resources
terraform import aws_security_group.example sg-xxx
```

#### Issue: Migration Script Failed

**Solution:**
```bash
# 1. STOP - Do not continue
# 2. Restore from backup
./infrastructure/scripts/rollback.sh dev <backup-id>

# 3. Review failure logs
cat infrastructure/terraform/migration-output.log | grep ERROR

# 4. Create GitHub issue with logs
```

---

## 📊 Monitoring & Observability

### Terraform State Drift Detection

```yaml
# Scheduled workflow (not included, but recommended)
on:
  schedule:
    - cron: '0 */6 * * *'  # Every 6 hours

jobs:
  drift-detection:
    runs-on: ubuntu-latest
    steps:
      - run: terraform plan -detailed-exitcode
```

### CloudWatch Integration

```hcl
resource "aws_cloudwatch_log_group" "vpc_flow_logs" {
  name              = "/aws/vpc/flow-logs/${var.environment}"
  retention_in_days = 30
}
```

### Metrics to Track

| Metric | Alert Threshold | Action |
|--------|-----------------|--------|
| Plan Exit Code | != 0 | Investigate drift |
| Apply Failures | > 0 | Review logs |
| Regression Test Failures | > 0 | Block deployments |
| State Size Growth | > 50% | Optimize state |

---

## 📚 Documentation

| Document | Purpose |
|----------|---------|
| [VPC_MIGRATION_GUIDE.md](./VPC_MIGRATION_GUIDE.md) | Complete migration instructions |
| [JENKINS_TO_GITHUB_ACTIONS.md](./JENKINS_TO_GITHUB_ACTIONS.md) | CI/CD migration guide |
| README.md (this file) | Infrastructure overview |

---

## 🎓 Best Practices

### 1. Never Commit Secrets
```bash
# Use GitHub Secrets, never hardcode
❌ aws_access_key = "AKIAIOSFODNN7EXAMPLE"
✅ Retrieved via OIDC
```

### 2. Always Use Remote State
```hcl
# Never use local state in production
terraform {
  backend "s3" {  # ← Remote backend
    bucket = "terraform-state"
    ...
  }
}
```

### 3. Tag Everything
```hcl
default_tags {
  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
    Project     = "FreightDirect"
  }
}
```

### 4. Use Workspaces or Separate State Files
```bash
# Option 1: Workspaces
terraform workspace new dev
terraform workspace new staging
terraform workspace new prod

# Option 2: Separate state files (recommended)
terraform init -backend-config="environments/dev/backend.hcl"
```

### 5. Implement State Locking
```hcl
backend "s3" {
  dynamodb_table = "terraform-locks"  # ← Prevents concurrent modifications
}
```

### 6. Regular Backups
```bash
# Automated via GitHub Actions
# Manual backup before major changes
./infrastructure/scripts/backup-state.sh prod manual-backup
```

---

## 🚦 Deployment Workflow

### Development Workflow

```bash
# 1. Create feature branch
git checkout -b feature/add-security-group

# 2. Make changes
vim infrastructure/terraform/main.tf

# 3. Create PR
git push origin feature/add-security-group
# → Triggers terraform-plan.yml
# → Posts plan to PR comments

# 4. Review plan, get approval

# 5. Merge PR
# → Does NOT auto-apply (safety)

# 6. Manual deploy
# Actions → Terraform Apply → Run workflow
#   Environment: dev
```

### Production Deployment

```
┌─────────────────┐
│  PR Created     │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Plan (Auto)    │  ← terraform-plan.yml
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Code Review    │  ← Team reviews plan output
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  PR Merged      │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Manual Trigger │  ← Actions → Terraform Apply
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Manual Approve │  ← 2 reviewers required (prod)
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Apply Execute  │  ← terraform-apply.yml
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Validation     │  ← Regression tests
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Success ✅     │
└─────────────────┘
```

---

## ✅ Quality Gates

### Pre-Merge
- [ ] Terraform `fmt` passes
- [ ] Terraform `validate` passes
- [ ] Checkov security scan passes
- [ ] tfsec scan passes
- [ ] Plan shows expected changes only
- [ ] Peer review completed

### Pre-Deploy
- [ ] State backup created
- [ ] Plan shows ZERO deletions (or approved)
- [ ] Lower environment validated
- [ ] Rollback plan documented
- [ ] Manual approval obtained

### Post-Deploy
- [ ] Regression tests pass
- [ ] No state drift
- [ ] Applications healthy
- [ ] Monitoring normal

---

## 📞 Support

- **Slack:** #infrastructure
- **Email:** devops@freightdirect.com
- **On-Call:** PagerDuty

---

**Infrastructure Team**  
Last Updated: 2024-01-15  
Version: 2.0.0

