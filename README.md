# 🏗️ Cigna Pipeline - Infrastructure & CI/CD

Complete infrastructure automation solution for VPC migration, GitHub Actions CI/CD, and comprehensive testing.

---

## 📦 What's Included

### 1. GitHub Actions Workflows (`.github/workflows/`)
- ✅ **terraform-plan.yml** - Automated planning on PRs
- ✅ **terraform-apply.yml** - Deployment with approval gates
- ✅ **vpc-migration.yml** - Golden VPC migration automation

### 2. Infrastructure Code (`infrastructure/terraform/`)
- ✅ VPC configuration with new Golden VPC module
- ✅ Multi-environment support (dev, staging, prod)
- ✅ Security groups and network configuration
- ✅ VPC endpoints for cost optimization

### 3. Automation Scripts (`infrastructure/scripts/`)
- ✅ **backup-state.sh** - Terraform state backup automation
- ✅ **rollback.sh** - Automated rollback with validation
- ✅ **regression-tests.sh** - 10 comprehensive network tests
- ✅ **analyze-plan.sh** - Destructive change detection
- ✅ **check-nat-gateways.sh** - NAT Gateway validation
- ✅ **post-apply-validation.sh** - Post-deployment checks

### 4. Comprehensive Documentation (`infrastructure/`)
- ✅ **README.md** - Complete infrastructure guide
- ✅ **VPC_MIGRATION_GUIDE.md** - Step-by-step migration instructions
- ✅ **JENKINS_TO_GITHUB_ACTIONS.md** - CI/CD migration guide

---

## 🚀 Quick Start

### Prerequisites
```bash
# Required tools
- AWS CLI configured
- Terraform >= 1.6.0
- jq (for JSON parsing)
- Git
```

### 1. Setup AWS OIDC for GitHub Actions

```bash
# Create OIDC provider
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com \
  --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1
```

### 2. Create IAM Roles

```bash
cd infrastructure/terraform
terraform init
# Review and apply IAM roles for GitHub Actions
```

### 3. Configure GitHub Secrets

Navigate to: **Repository → Settings → Secrets and variables → Actions**

Add these secrets:
```
AWS_ROLE_DEV=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Dev
AWS_ROLE_STAGING=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Staging
AWS_ROLE_PROD=arn:aws:iam::ACCOUNT_ID:role/GitHubActionsRole-Prod
TERRAFORM_BACKUP_BUCKET=terraform-state-backups
```

### 4. Initialize Terraform Backend

```bash
# Create S3 bucket for state
aws s3 mb s3://cigna-terraform-state

# Enable versioning
aws s3api put-bucket-versioning \
  --bucket cigna-terraform-state \
  --versioning-configuration Status=Enabled

# Create DynamoDB table for locking
aws dynamodb create-table \
  --table-name cigna-terraform-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST
```

---

## 📋 VPC Migration Process

### ⚠️ CRITICAL: Pre-Migration Checklist

- [ ] **Check for NAT Gateways** (migration script does NOT support them)
  ```bash
  ./infrastructure/scripts/check-nat-gateways.sh dev
  ```

- [ ] **Backup Terraform State**
  ```bash
  ./infrastructure/scripts/backup-state.sh dev migration-pre
  ```

- [ ] **Review Migration Guide**
  - See: `infrastructure/VPC_MIGRATION_GUIDE.md`

### Migration Workflow

#### Step 1: Test Environment (Dry Run)
```bash
# Via GitHub Actions
Actions → VPC Migration → Run workflow
  Environment: test
  Dry Run: true ✅
  Skip NAT Check: false
```

#### Step 2: Development Environment
```bash
# After dry run success
Actions → VPC Migration → Run workflow
  Environment: dev
  Dry Run: false
  Skip NAT Check: false

# Manual approval required ✋
# Review migration output carefully
```

#### Step 3: Validation
```bash
./infrastructure/scripts/regression-tests.sh dev
```

**Expected Output:**
```
✅ ALL TESTS PASSED
✅ Network configuration is healthy
```

---

## 🔄 GitHub Actions Workflows

### Terraform Plan (Automatic on PR)

**Triggers:** Pull requests to `main` branch

**What it does:**
1. Runs `terraform plan` for all environments
2. Security scans (Checkov, tfsec)
3. Analyzes for destructive changes
4. Posts plan output to PR comments
5. Uploads plan artifacts

**Example:**
```bash
git checkout -b feature/update-vpc
# Make changes
git push
# Create PR → Plan runs automatically
```

---

### Terraform Apply (Manual Deployment)

**Triggers:** Manual workflow dispatch

**What it does:**
1. Backs up current state
2. Runs terraform apply
3. Post-apply validation
4. Regression testing
5. Automatic rollback on failure

**Example:**
```bash
Actions → Terraform Apply → Run workflow
  Environment: dev
  Auto approve: false
```

---

## 🛠️ Automation Scripts

### State Backup
```bash
./infrastructure/scripts/backup-state.sh <environment> [backup-type]

# Examples:
./infrastructure/scripts/backup-state.sh dev regular
./infrastructure/scripts/backup-state.sh prod migration-before
```

### Rollback
```bash
./infrastructure/scripts/rollback.sh <environment> [backup-id]

# Example:
./infrastructure/scripts/rollback.sh dev
```

**What it does:**
- Creates pre-rollback snapshot
- Restores previous state
- Reverts code changes
- Validates rollback
- Runs regression tests
- Generates rollback report

### Regression Tests
```bash
./infrastructure/scripts/regression-tests.sh <environment>
```

**Tests 10 critical areas:**
1. ✅ VPC existence and configuration
2. ✅ Subnet configuration (public/private)
3. ✅ Internet Gateway
4. ✅ Route tables
5. ✅ Security groups
6. ✅ NAT Gateway check
7. ✅ Network connectivity
8. ✅ VPC endpoints
9. ✅ CIDR overlap
10. ✅ Resource tagging

### Plan Analysis
```bash
terraform plan -out=tfplan.binary
terraform show -json tfplan.binary > tfplan.json
./infrastructure/scripts/analyze-plan.sh tfplan.json
```

**Detects:**
- ❌ VPC deletions
- ❌ Subnet deletions
- ❌ Security group deletions
- ⚠️ Resource replacements
- 📊 Change summary

---

## 🔒 Security Features

### 1. OIDC Authentication (No Stored AWS Keys!)
```yaml
# Short-lived tokens, auto-rotated
- uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: ${{ secrets.AWS_ROLE_DEV }}
```

### 2. State Encryption
```hcl
backend "s3" {
  encrypt = true  # AES-256 encryption
}
```

### 3. State Locking
```hcl
backend "s3" {
  dynamodb_table = "terraform-locks"  # Prevents concurrent modifications
}
```

### 4. Security Scanning
- **Checkov:** Infrastructure security scanning
- **tfsec:** Terraform-specific security checks

### 5. Approval Gates
- Manual approval required for production
- Environment protection rules
- Required reviewers

---

## 📊 Project Structure

```
Cigna-Pipeline/
├── .github/
│   └── workflows/
│       ├── terraform-plan.yml       # PR automation
│       ├── terraform-apply.yml      # Deployment
│       └── vpc-migration.yml        # Migration automation
│
├── infrastructure/
│   ├── terraform/
│   │   ├── main.tf                  # VPC configuration
│   │   ├── variables.tf             # Input variables
│   │   ├── outputs.tf               # Output values
│   │   └── environments/
│   │       ├── dev/
│   │       │   ├── terraform.tfvars
│   │       │   └── backend.hcl
│   │       ├── staging/
│   │       └── prod/
│   │
│   ├── scripts/
│   │   ├── backup-state.sh          # State backup
│   │   ├── rollback.sh              # Automated rollback
│   │   ├── regression-tests.sh      # Testing suite
│   │   ├── analyze-plan.sh          # Plan analysis
│   │   ├── check-nat-gateways.sh    # NAT validation
│   │   ├── check-vpc-config.sh      # VPC inventory
│   │   └── post-apply-validation.sh # Post-deploy checks
│   │
│   ├── README.md                    # Infrastructure guide
│   ├── VPC_MIGRATION_GUIDE.md       # Migration instructions
│   └── JENKINS_TO_GITHUB_ACTIONS.md # CI/CD migration
│
└── README.md (this file)
```

---

## 📚 Documentation

| Document | Purpose | When to Use |
|----------|---------|-------------|
| **README.md** (this file) | Quick start guide | Getting started |
| **infrastructure/README.md** | Complete infrastructure docs | Day-to-day operations |
| **VPC_MIGRATION_GUIDE.md** | Migration procedures | During VPC migration |
| **JENKINS_TO_GITHUB_ACTIONS.md** | CI/CD migration | Jenkins to GH Actions migration |

---

## ⚠️ Important Notes

### NAT Gateway Limitation
**The migration script DOES NOT support NAT Gateways.**

If you have NAT Gateways:
1. Check with: `./infrastructure/scripts/check-nat-gateways.sh <env>`
2. See manual migration section in `VPC_MIGRATION_GUIDE.md`
3. Contact infrastructure team

### One-Time Script Execution
**Run migration script ONLY ONCE per environment.**

Running multiple times will corrupt Terraform state.

### Required Reviews
- **Development:** 1 reviewer
- **Staging:** 2 reviewers
- **Production:** 2 reviewers + architect approval

---

## 🎯 Success Criteria

Migration/Deployment is successful when:
- ✅ Zero unplanned downtime
- ✅ No resource deletions (unless planned)
- ✅ All regression tests passing
- ✅ Terraform plan shows no drift
- ✅ Applications functioning normally

---

## 🐛 Common Issues & Solutions

### Issue: "Access Denied" in GitHub Actions
**Solution:** Verify OIDC provider and IAM role trust policy

### Issue: State Lock Error
**Solution:** Check DynamoDB table, use `terraform force-unlock` if safe

### Issue: NAT Gateways Detected
**Solution:** See manual migration section in VPC_MIGRATION_GUIDE.md

### Issue: Plan Shows Unexpected Deletions
**Solution:** 
1. **STOP** - Do not apply
2. Run rollback script
3. Investigate root cause

---

## 📞 Support

- **Documentation:** See `infrastructure/` folder
- **Issues:** Create GitHub issue with logs
- **Emergency:** Use rollback script

---

## ✅ Next Steps

1. **Read Documentation**
   - [ ] Review `infrastructure/README.md`
   - [ ] Read `VPC_MIGRATION_GUIDE.md`

2. **Setup AWS**
   - [ ] Configure OIDC provider
   - [ ] Create IAM roles
   - [ ] Setup S3 backend

3. **Configure GitHub**
   - [ ] Add secrets
   - [ ] Configure environments
   - [ ] Set up branch protection

4. **Test Workflows**
   - [ ] Run terraform plan on test PR
   - [ ] Test migration in test environment
   - [ ] Validate rollback procedure

5. **Production Ready**
   - [ ] Migrate dev environment
   - [ ] Migrate staging environment
   - [ ] Migrate production environment

---

## 🎓 Training Resources

- **GitHub Actions:** https://docs.github.com/actions
- **Terraform Best Practices:** https://www.terraform.io/docs/cloud/guides/recommended-practices/index.html
- **AWS VPC Guide:** https://docs.aws.amazon.com/vpc/latest/userguide/
- **OIDC with AWS:** https://docs.github.com/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services

---

**Infrastructure Team**  
**Version:** 2.0.0  
**Last Updated:** 2024-01-15

**🚀 Ready to deploy secure, automated infrastructure!**

