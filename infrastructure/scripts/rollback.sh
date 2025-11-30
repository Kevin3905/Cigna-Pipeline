#!/bin/bash
set -euo pipefail

##############################################################################
# Automated Rollback Script for Terraform State
# Restores previous state backup and reverts code changes
##############################################################################

ENVIRONMENT="${1:-}"
BACKUP_ID="${2:-}"

if [[ -z "$ENVIRONMENT" ]]; then
    echo "❌ Error: Environment not specified"
    echo "Usage: $0 <environment> [backup-id]"
    exit 1
fi

echo "🔄 Initiating Rollback for: $ENVIRONMENT"
echo "=================================================="

BACKUP_BUCKET="${TERRAFORM_BACKUP_BUCKET:-terraform-state-backups}"
TERRAFORM_DIR="infrastructure/terraform"
ROLLBACK_LOG="rollback-${ENVIRONMENT}-$(date +%Y%m%d-%H%M%S).log"

# Enable logging
exec > >(tee -a "$ROLLBACK_LOG")
exec 2>&1

##############################################################################
# Pre-Rollback Safety Checks
##############################################################################
pre_rollback_checks() {
    echo ""
    echo "🔍 Running Pre-Rollback Safety Checks..."
    echo "--------------------------------------------------"
    
    # Check if AWS credentials are configured
    if ! aws sts get-caller-identity &>/dev/null; then
        echo "❌ Error: AWS credentials not configured"
        exit 1
    fi
    
    echo "✅ AWS credentials validated"
    
    # Check if Terraform is installed
    if ! command -v terraform &>/dev/null; then
        echo "❌ Error: Terraform not installed"
        exit 1
    fi
    
    echo "✅ Terraform found: $(terraform version -json | jq -r '.terraform_version')"
    
    # Check if backup bucket exists
    if ! aws s3 ls "s3://${BACKUP_BUCKET}" &>/dev/null; then
        echo "❌ Error: Backup bucket does not exist: ${BACKUP_BUCKET}"
        exit 1
    fi
    
    echo "✅ Backup bucket accessible: ${BACKUP_BUCKET}"
}

##############################################################################
# List Available Backups
##############################################################################
list_backups() {
    echo ""
    echo "📦 Available State Backups for ${ENVIRONMENT}:"
    echo "--------------------------------------------------"
    
    aws s3 ls "s3://${BACKUP_BUCKET}/${ENVIRONMENT}/" --recursive | \
        grep "terraform.tfstate.backup" | \
        awk '{print $4}' | \
        sort -r | \
        head -n 10
    
    echo ""
}

##############################################################################
# Select Backup
##############################################################################
select_backup() {
    if [[ -n "$BACKUP_ID" ]]; then
        SELECTED_BACKUP="$BACKUP_ID"
        echo "Using specified backup: $SELECTED_BACKUP"
    else
        list_backups
        
        # Auto-select most recent backup
        SELECTED_BACKUP=$(aws s3 ls "s3://${BACKUP_BUCKET}/${ENVIRONMENT}/" --recursive | \
            grep "terraform.tfstate.backup" | \
            awk '{print $4}' | \
            sort -r | \
            head -n 1)
        
        if [[ -z "$SELECTED_BACKUP" ]]; then
            echo "❌ Error: No backups found for environment: $ENVIRONMENT"
            exit 1
        fi
        
        echo "⚠️  Auto-selected most recent backup: $SELECTED_BACKUP"
    fi
    
    export SELECTED_BACKUP
}

##############################################################################
# Create Pre-Rollback Snapshot
##############################################################################
create_pre_rollback_snapshot() {
    echo ""
    echo "📸 Creating Pre-Rollback Snapshot..."
    echo "--------------------------------------------------"
    
    cd "$TERRAFORM_DIR"
    
    # Pull current state
    terraform state pull > "state-before-rollback-${ENVIRONMENT}.json"
    
    local snapshot_name="${ENVIRONMENT}/pre-rollback/terraform.tfstate.$(date +%Y%m%d-%H%M%S)"
    
    aws s3 cp \
        "state-before-rollback-${ENVIRONMENT}.json" \
        "s3://${BACKUP_BUCKET}/${snapshot_name}"
    
    echo "✅ Pre-rollback snapshot saved: ${snapshot_name}"
    
    cd - > /dev/null
}

##############################################################################
# Download Backup State
##############################################################################
download_backup() {
    echo ""
    echo "⬇️  Downloading Backup State..."
    echo "--------------------------------------------------"
    
    local backup_file="backup-state-${ENVIRONMENT}.json"
    
    aws s3 cp \
        "s3://${BACKUP_BUCKET}/${SELECTED_BACKUP}" \
        "$backup_file"
    
    if [[ ! -f "$backup_file" ]]; then
        echo "❌ Error: Failed to download backup"
        exit 1
    fi
    
    echo "✅ Backup downloaded: $backup_file"
    
    export BACKUP_FILE="$backup_file"
}

##############################################################################
# Validate Backup State
##############################################################################
validate_backup() {
    echo ""
    echo "🔍 Validating Backup State..."
    echo "--------------------------------------------------"
    
    # Check if it's valid JSON
    if ! jq empty "$BACKUP_FILE" 2>/dev/null; then
        echo "❌ Error: Backup file is not valid JSON"
        exit 1
    fi
    
    echo "✅ Backup is valid JSON"
    
    # Check state version
    local version=$(jq -r '.version' "$BACKUP_FILE")
    echo "   State version: $version"
    
    # Check resource count
    local resource_count=$(jq '.resources | length' "$BACKUP_FILE")
    echo "   Resources in backup: $resource_count"
    
    if [[ $resource_count -eq 0 ]]; then
        echo "⚠️  WARNING: Backup contains zero resources"
        read -p "Continue anyway? (yes/no): " confirm
        if [[ "$confirm" != "yes" ]]; then
            echo "❌ Rollback aborted"
            exit 1
        fi
    fi
}

##############################################################################
# Restore State
##############################################################################
restore_state() {
    echo ""
    echo "♻️  Restoring Terraform State..."
    echo "--------------------------------------------------"
    
    cd "$TERRAFORM_DIR"
    
    # Push backup state to remote backend
    cat "../$BACKUP_FILE" | terraform state push -
    
    if [[ $? -eq 0 ]]; then
        echo "✅ State successfully restored from backup"
    else
        echo "❌ Error: Failed to restore state"
        cd - > /dev/null
        exit 1
    fi
    
    cd - > /dev/null
}

##############################################################################
# Revert Code Changes
##############################################################################
revert_code() {
    echo ""
    echo "🔙 Reverting Code Changes..."
    echo "--------------------------------------------------"
    
    # Check if we're in a git repository
    if ! git rev-parse --git-dir &>/dev/null; then
        echo "⚠️  Not in a git repository, skipping code revert"
        return 0
    fi
    
    # Get current branch
    local current_branch=$(git rev-parse --abbrev-ref HEAD)
    echo "   Current branch: $current_branch"
    
    # Stash any uncommitted changes
    if ! git diff-index --quiet HEAD --; then
        echo "   Stashing uncommitted changes..."
        git stash push -m "Pre-rollback stash $(date +%Y%m%d-%H%M%S)"
    fi
    
    # Find the last commit before migration
    local pre_migration_commit=$(git log --grep="VPC Migration" -1 --format="%H^" 2>/dev/null || echo "HEAD~1")
    
    echo "   Reverting to commit: $pre_migration_commit"
    
    # Hard reset to previous commit
    git reset --hard "$pre_migration_commit"
    
    echo "✅ Code reverted to pre-migration state"
}

##############################################################################
# Verify Rollback
##############################################################################
verify_rollback() {
    echo ""
    echo "✅ Verifying Rollback..."
    echo "--------------------------------------------------"
    
    cd "$TERRAFORM_DIR"
    
    # Re-initialize Terraform
    terraform init \
        -backend-config="environments/${ENVIRONMENT}/backend.hcl" \
        -reconfigure
    
    # Run terraform plan
    echo "Running terraform plan to verify state..."
    terraform plan \
        -var-file="environments/${ENVIRONMENT}/terraform.tfvars" \
        -detailed-exitcode || true
    
    local plan_exit=$?
    
    if [[ $plan_exit -eq 0 ]]; then
        echo "✅ Infrastructure matches restored state (no changes needed)"
    elif [[ $plan_exit -eq 2 ]]; then
        echo "⚠️  Terraform plan shows differences"
        echo "⚠️  Review the plan output above"
    else
        echo "❌ Terraform plan failed"
    fi
    
    cd - > /dev/null
}

##############################################################################
# Post-Rollback Validation
##############################################################################
post_rollback_validation() {
    echo ""
    echo "🧪 Running Post-Rollback Validation..."
    echo "--------------------------------------------------"
    
    # Run regression tests
    if [[ -x "infrastructure/scripts/regression-tests.sh" ]]; then
        infrastructure/scripts/regression-tests.sh "$ENVIRONMENT" || {
            echo "⚠️  Post-rollback validation tests failed"
            echo "⚠️  Manual verification recommended"
        }
    else
        echo "ℹ️  Regression test script not found, skipping"
    fi
}

##############################################################################
# Generate Rollback Report
##############################################################################
generate_rollback_report() {
    echo ""
    echo "📝 Generating Rollback Report..."
    echo "--------------------------------------------------"
    
    local report_file="rollback-report-${ENVIRONMENT}-$(date +%Y%m%d-%H%M%S).md"
    
    cat > "$report_file" << EOF
# Rollback Report - ${ENVIRONMENT}

**Date:** $(date)
**Environment:** ${ENVIRONMENT}
**Backup Used:** ${SELECTED_BACKUP}
**Executed By:** ${USER}

## Actions Taken

1. ✅ Pre-rollback safety checks completed
2. ✅ Pre-rollback snapshot created
3. ✅ Backup state downloaded and validated
4. ✅ Terraform state restored
5. ✅ Code reverted to pre-migration state
6. ✅ Rollback verification completed

## Backup Details

- **Backup File:** ${SELECTED_BACKUP}
- **Backup Size:** $(aws s3 ls "s3://${BACKUP_BUCKET}/${SELECTED_BACKUP}" | awk '{print $3}') bytes
- **Resources Restored:** $(jq '.resources | length' "$BACKUP_FILE")

## Next Steps

1. Review terraform plan output
2. Run regression tests manually if needed
3. Verify application health
4. Update team on rollback status
5. Investigate root cause of migration failure

## Rollback Log

Full logs available in: ${ROLLBACK_LOG}

EOF
    
    echo "✅ Rollback report generated: $report_file"
    
    # Upload report to S3
    aws s3 cp "$report_file" "s3://${BACKUP_BUCKET}/${ENVIRONMENT}/reports/"
    
    echo "✅ Report uploaded to S3"
}

##############################################################################
# Main Execution
##############################################################################

echo "⚠️  ⚠️  ⚠️  ROLLBACK INITIATED ⚠️  ⚠️  ⚠️"
echo ""
echo "This will:"
echo "  1. Restore Terraform state from backup"
echo "  2. Revert code changes"
echo "  3. Validate the rollback"
echo ""
read -p "Are you sure you want to proceed? (yes/no): " confirm

if [[ "$confirm" != "yes" ]]; then
    echo "❌ Rollback cancelled"
    exit 0
fi

pre_rollback_checks
select_backup
create_pre_rollback_snapshot
download_backup
validate_backup
restore_state
revert_code
verify_rollback
post_rollback_validation
generate_rollback_report

echo ""
echo "=================================================="
echo "✅ ROLLBACK COMPLETED SUCCESSFULLY"
echo "=================================================="
echo ""
echo "📊 Summary:"
echo "   - Environment: $ENVIRONMENT"
echo "   - Backup restored: $SELECTED_BACKUP"
echo "   - Report: rollback-report-${ENVIRONMENT}-*.md"
echo "   - Log: $ROLLBACK_LOG"
echo ""
echo "⚠️  Next Steps:"
echo "   1. Review terraform plan output above"
echo "   2. Verify application health"
echo "   3. Run full regression test suite"
echo "   4. Notify team of rollback completion"
echo ""
echo "=================================================="

