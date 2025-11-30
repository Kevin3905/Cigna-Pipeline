#!/bin/bash
set -euo pipefail

##############################################################################
# Terraform State Backup Script
# Creates timestamped backups of Terraform state to S3
##############################################################################

ENVIRONMENT="${1:-}"
BACKUP_TYPE="${2:-regular}"  # regular, migration-pre, migration-before, etc.

if [[ -z "$ENVIRONMENT" ]]; then
    echo "❌ Error: Environment not specified"
    echo "Usage: $0 <environment> [backup-type]"
    exit 1
fi

BACKUP_BUCKET="${TERRAFORM_BACKUP_BUCKET:-terraform-state-backups}"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_ID="${ENVIRONMENT}/${BACKUP_TYPE}/terraform.tfstate.backup-${TIMESTAMP}"

echo "💾 Creating Terraform State Backup"
echo "=================================================="
echo "Environment: $ENVIRONMENT"
echo "Backup Type: $BACKUP_TYPE"
echo "Timestamp:   $TIMESTAMP"
echo "Bucket:      $BACKUP_BUCKET"
echo "=================================================="

# Check if backup bucket exists
if ! aws s3 ls "s3://${BACKUP_BUCKET}" &>/dev/null; then
    echo "Creating backup bucket..."
    aws s3 mb "s3://${BACKUP_BUCKET}"
    
    # Enable versioning
    aws s3api put-bucket-versioning \
        --bucket "$BACKUP_BUCKET" \
        --versioning-configuration Status=Enabled
    
    # Enable encryption
    aws s3api put-bucket-encryption \
        --bucket "$BACKUP_BUCKET" \
        --server-side-encryption-configuration '{
            "Rules": [{
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }]
        }'
    
    echo "✅ Backup bucket created and configured"
fi

# Pull current state
cd infrastructure/terraform

echo "Pulling current state..."
terraform state pull > "current-state-${ENVIRONMENT}.json"

if [[ ! -s "current-state-${ENVIRONMENT}.json" ]]; then
    echo "❌ Error: State file is empty"
    exit 1
fi

# Validate state JSON
if ! jq empty "current-state-${ENVIRONMENT}.json" 2>/dev/null; then
    echo "❌ Error: State file is not valid JSON"
    exit 1
fi

# Get state metadata
RESOURCE_COUNT=$(jq '.resources | length' "current-state-${ENVIRONMENT}.json")
STATE_VERSION=$(jq -r '.version' "current-state-${ENVIRONMENT}.json")
TERRAFORM_VERSION=$(jq -r '.terraform_version' "current-state-${ENVIRONMENT}.json")

echo ""
echo "📊 State Metadata:"
echo "   Resources: $RESOURCE_COUNT"
echo "   State Version: $STATE_VERSION"
echo "   Terraform Version: $TERRAFORM_VERSION"

# Upload to S3
echo ""
echo "Uploading backup to S3..."

aws s3 cp \
    "current-state-${ENVIRONMENT}.json" \
    "s3://${BACKUP_BUCKET}/${BACKUP_ID}" \
    --metadata "environment=${ENVIRONMENT},backup-type=${BACKUP_TYPE},resource-count=${RESOURCE_COUNT}"

if [[ $? -eq 0 ]]; then
    echo "✅ Backup uploaded successfully"
    echo "   Location: s3://${BACKUP_BUCKET}/${BACKUP_ID}"
else
    echo "❌ Failed to upload backup"
    exit 1
fi

# Create backup metadata file
cat > "backup-metadata-${TIMESTAMP}.json" << EOF
{
  "backup_id": "${BACKUP_ID}",
  "environment": "${ENVIRONMENT}",
  "backup_type": "${BACKUP_TYPE}",
  "timestamp": "${TIMESTAMP}",
  "resource_count": ${RESOURCE_COUNT},
  "state_version": "${STATE_VERSION}",
  "terraform_version": "${TERRAFORM_VERSION}",
  "created_by": "${USER:-unknown}",
  "s3_location": "s3://${BACKUP_BUCKET}/${BACKUP_ID}"
}
EOF

aws s3 cp \
    "backup-metadata-${TIMESTAMP}.json" \
    "s3://${BACKUP_BUCKET}/${ENVIRONMENT}/metadata/backup-${TIMESTAMP}.json"

# Cleanup local files
rm -f "current-state-${ENVIRONMENT}.json"
rm -f "backup-metadata-${TIMESTAMP}.json"

echo ""
echo "=================================================="
echo "✅ BACKUP COMPLETED SUCCESSFULLY"
echo "=================================================="
echo "Backup ID: ${BACKUP_ID}"
echo ""

# Output for GitHub Actions
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "backup_id=${BACKUP_ID}" >> "$GITHUB_OUTPUT"
    echo "backup_timestamp=${TIMESTAMP}" >> "$GITHUB_OUTPUT"
fi

cd - > /dev/null

