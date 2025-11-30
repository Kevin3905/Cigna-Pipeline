# 🏗️ Golden VPC Migration Guide

Complete guide for migrating from old Golden VPC module to the new version using automated GitHub Actions workflows.

---

## ⚠️ CRITICAL WARNINGS

### 🚨 NAT Gateway Limitation
**The migration script DOES NOT support NAT Gateways.**

If your VPC has NAT Gateways:
1. **STOP** - Do not run automated migration
2. Manual migration required
3. Contact cloud architecture team
4. See section: [Manual NAT Gateway Migration](#manual-nat-gateway-migration)

### 🚨 One-Time Execution Only
**Run migration script ONLY ONCE per environment.**

Multiple executions will corrupt Terraform state.

### 🚨 Review Every Output
**DO NOT run this script blindly.**

- Review every `terraform state mv` command
- Verify plan shows **ZERO** resource deletions
- Get peer review before applying

---

## 📋 Pre-Migration Checklist

### 1. Environment Assessment
- [ ] Identify all environments to migrate (dev, staging, prod)
- [ ] Verify no NAT Gateways exist (use workflow or script)
- [ ] Document current VPC topology
- [ ] List all dependent applications
- [ ] Schedule migration windows

### 2. Backup Preparation
- [ ] Backup all Terraform state files
- [ ] Export current infrastructure configuration
- [ ] Take screenshots of critical resources
- [ ] Document rollback procedures
- [ ] Test state restoration in non-prod

### 3. Team Readiness
- [ ] Notify stakeholders of migration
- [ ] Establish communication channels
- [ ] Define escalation paths
- [ ] Schedule go/no-go meeting
- [ ] Ensure 24/7 support available

### 4. Technical Prerequisites
- [ ] GitHub Actions workflows deployed
- [ ] AWS OIDC configured
- [ ] IAM roles created per environment
- [ ] S3 backup bucket created
- [ ] Team has proper AWS/GitHub permissions

---

## 🚀 Migration Execution

### Phase 1: Test Environment (Dry Run)

**Purpose:** Practice migration in isolated environment

```bash
# 1. Trigger migration workflow
GitHub Actions → VPC Migration → Run workflow
  - Environment: test
  - Dry Run: true
  - Skip NAT Check: false

# 2. Review outputs carefully
- Check for any errors in migration script
- Verify plan shows expected changes
- Ensure NO destructive operations

# 3. Analyze results
- Download migration artifacts
- Review plan output line-by-line
- Document any issues
```

**Success Criteria:**
- ✅ Migration script completes without errors
- ✅ Terraform plan shows **ZERO** deletions
- ✅ All resources accounted for in new module

---

### Phase 2: Development Environment

**Purpose:** First real environment migration

#### 2.1 Pre-Migration

```bash
# Run pre-migration checks
./infrastructure/scripts/check-nat-gateways.sh dev
./infrastructure/scripts/check-vpc-config.sh dev
./infrastructure/scripts/backup-state.sh dev migration-pre
```

**Expected Output:**
```
✅ No NAT Gateways found
✅ VPC configuration analyzed
   Subnets: 4
   Route Tables: 3
   Security Groups: 8
💾 State backup created
```

#### 2.2 Migration Execution

**Via GitHub Actions:**

1. Navigate to: **Actions → VPC Migration**
2. Click: **Run workflow**
3. Configure:
   ```yaml
   Environment: dev
   Dry Run: false
   Skip NAT Check: false
   ```
4. Click: **Run workflow**
5. **WAIT** for manual approval gate
6. **REVIEW** migration script output in workflow logs
7. **VERIFY** post-migration plan shows ZERO deletions
8. **APPROVE** if plan is safe

**Via CLI (Alternative):**

```bash
# Navigate to terraform directory
cd infrastructure/terraform

# Initialize with old module
terraform init -backend-config="environments/dev/backend.hcl"

# Backup state
terraform state pull > state-before-migration.json

# Fetch migration script
git fetch origin migration-scripts
git checkout origin/migration-scripts -- scripts/

# Run migration script
chmod +x ../../scripts/migrate_linux_amd64.sh
../../scripts/migrate_linux_amd64.sh 2>&1 | tee migration-output.log

# CRITICAL: Review migration output
cat migration-output.log | grep -i error
cat migration-output.log | grep -i warning

# Update module source in main.tf (if migration successful)
# Change from old module version to new module version

# Re-initialize with new module
terraform init -upgrade -backend-config="environments/dev/backend.hcl"

# CRITICAL: Run plan and review
terraform plan -var-file="environments/dev/terraform.tfvars" -out=post-migration.tfplan

# Analyze plan
../../infrastructure/scripts/analyze-plan.sh post-migration.tfplan

# If plan shows ZERO deletions, apply
terraform apply post-migration.tfplan
```

#### 2.3 Post-Migration Validation

```bash
# Run regression tests
./infrastructure/scripts/regression-tests.sh dev

# Expected Output:
# ✅ ALL TESTS PASSED
# ✅ Network configuration is healthy
```

**Manual Validation:**
- [ ] Applications still functional
- [ ] Database connectivity working
- [ ] Load balancers healthy
- [ ] No errors in application logs
- [ ] CloudWatch metrics normal

---

### Phase 3: Staging Environment

**Timing:** Wait 24-48 hours after dev migration

**Repeat Phase 2 steps** for staging environment

**Additional Checks:**
- Compare staging behavior to dev
- Run full integration test suite
- Perform load testing
- Validate monitoring and alerting

---

### Phase 4: Production Environment

**Timing:** Wait 1 week after staging migration

**Special Considerations:**
- [ ] Schedule during maintenance window
- [ ] Notify all stakeholders 48 hours in advance
- [ ] Have rollback plan ready
- [ ] Ensure senior engineers available
- [ ] Consider blue/green approach if possible

**Pre-Production Checklist:**
- [ ] Dev migration successful
- [ ] Staging migration successful
- [ ] No issues in lower environments
- [ ] Rollback procedure tested
- [ ] Change advisory board approval
- [ ] Executive sign-off

**Execution:**
```bash
# Production migration should use workflow
GitHub Actions → VPC Migration
  Environment: prod
  Dry Run: false  # After dry run review
```

**Post-Production:**
- Monitor for 24 hours
- Run hourly regression tests
- Track application metrics
- Review CloudWatch logs

---

## 📊 Migration Workflow Diagrams

### Automated GitHub Actions Flow

```
┌─────────────────────────────────────────────────────┐
│  Trigger: workflow_dispatch (Manual)                │
│  Inputs: environment, dry_run, skip_nat_check       │
└───────────────────┬─────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────┐
│  Pre-Migration Checks                               │
│  ✓ NAT Gateway validation                           │
│  ✓ VPC configuration analysis                       │
│  ✓ State backup                                     │
│  ✓ Migration report generation                      │
└───────────────────┬─────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────┐
│  Manual Approval Gate                               │
│  👤 Requires human approval                         │
│  📋 Review pre-migration report                     │
└───────────────────┬─────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────┐
│  Execute Migration                                  │
│  📥 Checkout migration scripts                      │
│  🔧 Run terraform state mv commands                 │
│  📝 Capture all output                              │
│  ⚡ Update module source                            │
└───────────────────┬─────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────┐
│  Post-Migration Validation                          │
│  ✓ Terraform plan (should show zero changes)        │
│  ✓ Analyze plan for destructive operations          │
│  ✓ Run connectivity tests                           │
│  ✓ Run regression test suite                        │
└───────────────────┬─────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────┐
│  Generate Migration Report                          │
│  📄 Create GitHub Issue with results                │
│  📦 Upload artifacts (logs, plans, state)           │
│  ✉️  Notify team                                    │
└─────────────────────────────────────────────────────┘
```

---

## 🔍 Troubleshooting

### Issue: State Move Failed

**Symptoms:**
```
Error: resource "aws_vpc.main" does not exist in state
```

**Solution:**
1. **STOP** - Do not proceed
2. Restore state from backup:
   ```bash
   ./infrastructure/scripts/rollback.sh dev <backup-id>
   ```
3. Investigate root cause
4. Contact migration team

### Issue: Plan Shows Resource Deletions

**Symptoms:**
```
Plan: 0 to add, 2 to change, 5 to destroy.
```

**Solution:**
1. **STOP** - Do NOT apply
2. Review which resources will be deleted
3. If critical resources (VPC, subnets, SGs):
   ```bash
   # Rollback immediately
   ./infrastructure/scripts/rollback.sh dev
   ```
4. File GitHub issue with plan output
5. Contact HashiCorp support if needed

### Issue: NAT Gateway Detected

**Symptoms:**
```
❌ NAT GATEWAYS DETECTED
⚠️  Migration script DOES NOT SUPPORT NAT Gateways
```

**Solution:**
See [Manual NAT Gateway Migration](#manual-nat-gateway-migration)

### Issue: Application Connectivity Lost

**Symptoms:**
- Application cannot reach database
- HTTP 503 errors
- Timeout errors

**Immediate Action:**
```bash
# 1. Verify security groups unchanged
aws ec2 describe-security-groups --group-ids sg-xxx

# 2. Check route tables
aws ec2 describe-route-tables --route-table-ids rtb-xxx

# 3. If issue persists, rollback
./infrastructure/scripts/rollback.sh prod <backup-id>
```

---

## 🔄 Rollback Procedures

### Automated Rollback

```bash
# Via workflow
GitHub Actions → Rollback → Run workflow
  Environment: dev
  Backup ID: dev/migration-before/terraform.tfstate.backup-20240115-143022

# Via script
./infrastructure/scripts/rollback.sh dev <backup-id>
```

### Manual Rollback

```bash
# 1. Download backup
aws s3 cp s3://terraform-state-backups/<backup-id> backup-state.json

# 2. Validate backup
jq empty backup-state.json

# 3. Restore state
cd infrastructure/terraform
cat backup-state.json | terraform state push -

# 4. Revert code
git reset --hard <pre-migration-commit>

# 5. Verify
terraform plan
```

### Rollback Validation

```bash
# Terraform plan should show no changes or expected diffs
terraform plan -detailed-exitcode

# Run regression tests
./infrastructure/scripts/regression-tests.sh dev

# Check application health
./infrastructure/scripts/check-app-health.sh dev
```

---

## 🛠️ Manual NAT Gateway Migration

If your VPC has NAT Gateways, follow these steps:

### Option 1: Remove NAT Gateways (If Possible)

```bash
# 1. Identify NAT Gateways
aws ec2 describe-nat-gateways \
  --filter "Name=vpc-id,Values=vpc-xxx" \
  --query 'NatGateways[*].[NatGatewayId,State]'

# 2. Update route tables to remove NAT routes
# 3. Delete NAT Gateways
aws ec2 delete-nat-gateway --nat-gateway-id nat-xxx

# 4. Release Elastic IPs
aws ec2 release-address --allocation-id eipalloc-xxx

# 5. Proceed with migration
```

### Option 2: Manual State Migration

```bash
# 1. Backup state
terraform state pull > state-backup.json

# 2. List NAT Gateway resources
terraform state list | grep nat_gateway

# 3. Manually move each NAT resource
terraform state mv \
  'module.old_vpc.aws_nat_gateway.main[0]' \
  'module.vpc.aws_nat_gateway.nat[0]'

# 4. Verify plan shows no changes
terraform plan
```

### Option 3: Recreate (If Acceptable Downtime)

```bash
# 1. Note all NAT Gateway configurations
# 2. Run migration (NAT Gateways will be recreated)
# 3. Accept brief connectivity interruption
# 4. Validate new NAT Gateways functional
```

---

## 📈 Success Metrics

Track these metrics post-migration:

| Metric | Target | How to Measure |
|--------|--------|----------------|
| **Zero Downtime** | 100% uptime | CloudWatch alarms |
| **No Resource Deletions** | 0 unplanned | Terraform plan analysis |
| **State Consistency** | `plan exit code 0` | `terraform plan -detailed-exitcode` |
| **Test Pass Rate** | 100% | Regression test output |
| **Rollback Time** | < 15 min | Timed drill |

---

## 📞 Support

### Escalation Path

1. **L1:** DevOps Team (#devops-support)
2. **L2:** Cloud Architecture (#cloud-architecture)
3. **L3:** HashiCorp Support (Enterprise only)
4. **L4:** AWS Enterprise Support

### Emergency Contacts

- **On-Call Engineer:** PagerDuty
- **Cloud Lead:** Slack @cloud-lead
- **CTO:** Emergency only

---

## ✅ Post-Migration Checklist

### Immediate (Day 0)
- [ ] Migration completed successfully
- [ ] Zero Terraform plan changes
- [ ] All regression tests passing
- [ ] Applications functioning normally
- [ ] Team notified of completion

### Short Term (Week 1)
- [ ] Daily drift detection
- [ ] Monitor error rates
- [ ] Review CloudWatch logs
- [ ] Run full integration tests
- [ ] Update documentation

### Long Term (Month 1)
- [ ] All environments migrated
- [ ] Jenkins pipelines decommissioned
- [ ] Team trained on new workflow
- [ ] Lessons learned documented
- [ ] Disaster recovery tested

---

## 📚 Additional Resources

- [Terraform State Management](https://www.terraform.io/docs/state)
- [AWS VPC Best Practices](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-best-practices.html)
- [GitHub Actions Security](https://docs.github.com/actions/security-guides)
- [Module Migration Scripts](https://github.com/YOUR_ORG/golden-vpc/tree/migration-scripts)

---

**Last Updated:** 2024-01-15  
**Owner:** Cloud Engineering Team  
**Review Cycle:** Quarterly

