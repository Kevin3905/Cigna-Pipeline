
# Jenkins Pipeline to GitHub Actions Migration Guide

## 📊 Side-by-Side Comparison

### Jenkins Pipeline (Old)
```groovy
pipeline {
    agent any
    
    environment {
        AWS_REGION = 'us-east-1'
        TF_VERSION = '1.6.0'
    }
    
    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }
        
        stage('Terraform Plan') {
            steps {
                sh 'terraform init'
                sh 'terraform plan -out=tfplan'
            }
        }
        
        stage('Approval') {
            when {
                branch 'main'
            }
            steps {
                input message: 'Approve deployment?'
            }
        }
        
        stage('Terraform Apply') {
            when {
                branch 'main'
            }
            steps {
                sh 'terraform apply tfplan'
            }
        }
    }
}
```

### GitHub Actions (New)
```yaml
name: Terraform Plan

on:
  pull_request:
    paths:
      - 'infrastructure/terraform/**'

permissions:
  id-token: write  # OIDC - No long-lived credentials!
  contents: read
  pull-requests: write

jobs:
  terraform-plan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Configure AWS (OIDC)
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ secrets.AWS_ROLE }}
          aws-region: us-east-1
      
      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: 1.6.0
      
      - name: Terraform Plan
        run: terraform plan -out=tfplan
```

---

## 🎯 Key Differences

| Feature | Jenkins | GitHub Actions |
|---------|---------|----------------|
| **Authentication** | AWS Keys in Jenkins | OIDC (No stored credentials) |
| **Agents** | Dedicated Jenkins agents | Ephemeral GitHub runners |
| **Approval Gates** | `input` step | Environment protection rules |
| **Secrets** | Jenkins Credentials Store | GitHub Secrets |
| **Trigger** | Webhook/SCM polling | Native GitHub events |
| **Logs** | Jenkins UI | GitHub UI |
| **Cost** | Self-hosted infrastructure | Pay-per-minute (free tier) |
| **Maintenance** | Jenkins upgrades required | Fully managed |

---

## 🔐 Security Improvements

### Jenkins (Old Approach)
```groovy
// ❌ Long-lived AWS credentials stored in Jenkins
withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', 
                  credentialsId: 'aws-credentials']]) {
    sh 'terraform apply'
}
```

### GitHub Actions (New Approach)
```yaml
# ✅ Short-lived OIDC tokens (no stored credentials)
- name: Configure AWS Credentials
  uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: arn:aws:iam::123456789012:role/GitHubActionsRole
    aws-region: us-east-1
    role-session-name: GH-Actions-${{ github.run_id }}
```

**Benefits:**
- ✅ No long-lived credentials
- ✅ Automatic token rotation
- ✅ Fine-grained IAM permissions per workflow
- ✅ Audit trail in CloudTrail

---

## 🚀 Migration Steps

### Step 1: Setup OIDC in AWS

```bash
# Create OIDC provider for GitHub Actions
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com \
  --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1
```

### Step 2: Create IAM Role

```hcl
resource "aws_iam_role" "github_actions" {
  name = "GitHubActionsRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRoleWithWebIdentity"
        Effect = "Allow"
        Principal = {
          Federated = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
        }
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = "repo:YOUR_ORG/YOUR_REPO:*"
          }
        }
      }
    ]
  })
}
```

### Step 3: Attach Policies

```hcl
resource "aws_iam_role_policy_attachment" "github_actions_terraform" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}
```

### Step 4: Configure GitHub Secrets

```bash
# In GitHub repo settings → Secrets and variables → Actions
AWS_ROLE_DEV=arn:aws:iam::123456789012:role/GitHubActionsRole-Dev
AWS_ROLE_STAGING=arn:aws:iam::123456789012:role/GitHubActionsRole-Staging
AWS_ROLE_PROD=arn:aws:iam::123456789012:role/GitHubActionsRole-Prod
TERRAFORM_BACKUP_BUCKET=terraform-state-backups
```

### Step 5: Migrate Jenkinsfile Logic

| Jenkins Concept | GitHub Actions Equivalent |
|-----------------|---------------------------|
| `pipeline {}` | `jobs:` |
| `agent any` | `runs-on: ubuntu-latest` |
| `stage()` | `- name:` (step) |
| `when { branch }` | `if: github.ref == 'refs/heads/main'` |
| `input` | `environment:` (with protection rules) |
| `withCredentials` | `aws-actions/configure-aws-credentials` |
| `sh 'command'` | `run: command` |

---

## 📋 Jenkins to GitHub Actions Translation Table

### Common Patterns

#### 1. Conditional Execution

**Jenkins:**
```groovy
when {
    branch 'main'
    environment name: 'DEPLOY', value: 'true'
}
```

**GitHub Actions:**
```yaml
if: github.ref == 'refs/heads/main' && github.event_name == 'push'
```

#### 2. Matrix Builds

**Jenkins:**
```groovy
matrix {
    axes {
        axis {
            name 'ENVIRONMENT'
            values 'dev', 'staging', 'prod'
        }
    }
}
```

**GitHub Actions:**
```yaml
strategy:
  matrix:
    environment: [dev, staging, prod]
```

#### 3. Parallel Execution

**Jenkins:**
```groovy
parallel {
    stage('Test 1') { sh 'test1.sh' }
    stage('Test 2') { sh 'test2.sh' }
}
```

**GitHub Actions:**
```yaml
jobs:
  test1:
    runs-on: ubuntu-latest
    steps:
      - run: test1.sh
  test2:
    runs-on: ubuntu-latest
    steps:
      - run: test2.sh
```

#### 4. Artifacts

**Jenkins:**
```groovy
archiveArtifacts artifacts: 'tfplan', fingerprint: true
```

**GitHub Actions:**
```yaml
- uses: actions/upload-artifact@v3
  with:
    name: tfplan
    path: tfplan
```

---

## 🎯 Environment Protection Rules (Replaces Jenkins Input)

### GitHub Environment Setup

1. **Navigate to:** Repository → Settings → Environments
2. **Create environments:** `dev`, `staging`, `prod`
3. **Configure protection rules:**

#### Production Environment
```yaml
Protection rules:
  ✅ Required reviewers: 2
  ✅ Wait timer: 0 minutes
  ✅ Deployment branches: main only
  ✅ Environment secrets:
     - AWS_ROLE_PROD
```

#### Workflow Usage
```yaml
jobs:
  deploy-prod:
    environment:
      name: prod  # Triggers protection rules
      url: https://prod.example.com
    steps:
      - name: Deploy
        run: terraform apply
```

---

## 📊 Feature Parity Matrix

| Feature | Jenkins | GitHub Actions | Migration Notes |
|---------|---------|----------------|-----------------|
| **Manual Approval** | `input` step | Environment protection | ✅ Better: Integrated with GitHub |
| **Matrix Builds** | `matrix {}` | `strategy.matrix` | ✅ Identical functionality |
| **Parallel Jobs** | `parallel {}` | Multiple jobs | ✅ Simpler syntax |
| **Artifacts** | `archiveArtifacts` | `upload-artifact` | ✅ 90-day retention |
| **Notifications** | Plugins | GitHub native + Actions | ✅ Built-in |
| **Caching** | Plugins | `actions/cache` | ✅ Faster, automatic |
| **Self-Hosted Runners** | Jenkins agents | Self-hosted runners | ✅ Supported |
| **Secrets** | Credentials store | GitHub Secrets | ✅ More secure (OIDC) |
| **Audit Logs** | Jenkins logs | GitHub audit log | ✅ Better compliance |

---

## 🔄 Workflow Migration Checklist

### Pre-Migration
- [ ] Audit all Jenkins pipelines
- [ ] Document current triggers and schedules
- [ ] List all credentials used
- [ ] Identify custom Jenkins plugins
- [ ] Map approval processes

### Migration
- [ ] Setup OIDC provider in AWS
- [ ] Create IAM roles per environment
- [ ] Configure GitHub environments
- [ ] Add required secrets
- [ ] Translate Jenkinsfile to workflow YAML
- [ ] Test in non-prod environment
- [ ] Configure branch protection rules

### Post-Migration
- [ ] Parallel run Jenkins + GitHub Actions
- [ ] Compare outputs and execution times
- [ ] Train team on new workflows
- [ ] Update documentation
- [ ] Decommission Jenkins pipelines

---

## 💡 Best Practices

### 1. Reusable Workflows
```yaml
# .github/workflows/reusable-terraform.yml
on:
  workflow_call:
    inputs:
      environment:
        required: true
        type: string

jobs:
  terraform:
    runs-on: ubuntu-latest
    steps:
      - uses: ./.github/actions/terraform-deploy
        with:
          environment: ${{ inputs.environment }}
```

### 2. Composite Actions
```yaml
# .github/actions/terraform-deploy/action.yml
name: 'Terraform Deploy'
inputs:
  environment:
    required: true

runs:
  using: 'composite'
  steps:
    - run: terraform init
    - run: terraform apply
```

### 3. Workflow Dispatch
```yaml
on:
  workflow_dispatch:
    inputs:
      environment:
        type: choice
        options: [dev, staging, prod]
      dry_run:
        type: boolean
        default: true
```

---

## 📈 Performance Comparison

| Metric | Jenkins | GitHub Actions | Improvement |
|--------|---------|----------------|-------------|
| **Startup Time** | 30-60s | 5-10s | ⬆️ 6x faster |
| **Cache Hit** | Plugin dependent | Built-in | ⬆️ Consistent |
| **Concurrent Jobs** | Limited by agents | 20+ concurrent | ⬆️ Better scale |
| **Setup Time** | Days (infrastructure) | Minutes (config) | ⬆️ 100x faster |

---

## 🎓 Training Resources

- **GitHub Actions Docs:** https://docs.github.com/actions
- **Terraform + GitHub Actions:** https://github.com/hashicorp/setup-terraform
- **AWS OIDC Setup:** https://docs.github.com/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services

---

## ✅ Success Criteria

Migration is successful when:
- ✅ All pipelines translated to workflows
- ✅ OIDC authentication working
- ✅ Approval gates functioning
- ✅ No long-lived credentials
- ✅ Team trained on new system
- ✅ Jenkins decommissioned

