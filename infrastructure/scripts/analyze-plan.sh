#!/bin/bash
set -euo pipefail

##############################################################################
# Analyze Terraform Plan for Destructive Changes
# Usage: ./analyze-plan.sh <plan-json-file>
##############################################################################

PLAN_FILE="${1:-tfplan.json}"
EXIT_CODE=0

echo "🔍 Analyzing Terraform Plan: $PLAN_FILE"
echo "=================================================="

# Check if jq is installed
if ! command -v jq &> /dev/null; then
    echo "❌ Error: jq is required but not installed"
    exit 1
fi

if [[ ! -f "$PLAN_FILE" ]]; then
    echo "❌ Error: Plan file not found: $PLAN_FILE"
    exit 1
fi

# Extract resource changes
RESOURCE_CHANGES=$(jq '.resource_changes' "$PLAN_FILE")

# Count changes by action
CREATE=$(echo "$RESOURCE_CHANGES" | jq '[.[] | select(.change.actions | contains(["create"]))] | length')
UPDATE=$(echo "$RESOURCE_CHANGES" | jq '[.[] | select(.change.actions | contains(["update"]))] | length')
DELETE=$(echo "$RESOURCE_CHANGES" | jq '[.[] | select(.change.actions | contains(["delete"]) and (contains(["create"]) | not))] | length')
REPLACE=$(echo "$RESOURCE_CHANGES" | jq '[.[] | select(.change.actions | contains(["delete", "create"]))] | length')
NO_OP=$(echo "$RESOURCE_CHANGES" | jq '[.[] | select(.change.actions | contains(["no-op"]))] | length')

echo "📊 Change Summary:"
echo "  ✅ Create:  $CREATE"
echo "  🔄 Update:  $UPDATE"
echo "  ❌ Delete:  $DELETE"
echo "  ⚠️  Replace: $REPLACE"
echo "  ⏸️  No-op:   $NO_OP"
echo ""

# Check for critical resource deletions
echo "🔎 Checking for critical resource deletions..."

CRITICAL_RESOURCES=(
    "aws_vpc"
    "aws_subnet"
    "aws_route_table"
    "aws_internet_gateway"
    "aws_security_group"
    "aws_db_instance"
    "aws_elasticache_cluster"
    "aws_ecs_cluster"
    "aws_eks_cluster"
)

CRITICAL_DELETIONS=()

for resource in "${CRITICAL_RESOURCES[@]}"; do
    DELETIONS=$(echo "$RESOURCE_CHANGES" | jq -r --arg type "$resource" \
        '.[] | select(.type == $type and (.change.actions | contains(["delete"]) and (contains(["create"]) | not))) | .address')
    
    if [[ -n "$DELETIONS" ]]; then
        echo "  ❌ CRITICAL: $resource will be deleted:"
        echo "$DELETIONS" | while read -r addr; do
            echo "     - $addr"
            CRITICAL_DELETIONS+=("$addr")
        done
        EXIT_CODE=1
    fi
done

# Check for VPC replacements
VPC_REPLACEMENTS=$(echo "$RESOURCE_CHANGES" | jq -r \
    '.[] | select(.type == "aws_vpc" and (.change.actions | contains(["delete", "create"]))) | .address')

if [[ -n "$VPC_REPLACEMENTS" ]]; then
    echo "  ⚠️  VPC REPLACEMENT DETECTED (DANGEROUS):"
    echo "$VPC_REPLACEMENTS" | while read -r addr; do
        echo "     - $addr"
    done
    EXIT_CODE=1
fi

# Check for subnet changes
SUBNET_CHANGES=$(echo "$RESOURCE_CHANGES" | jq -r \
    '.[] | select(.type == "aws_subnet" and (.change.actions | contains(["delete"]))) | .address')

if [[ -n "$SUBNET_CHANGES" ]]; then
    echo "  ⚠️  SUBNET DELETION/REPLACEMENT DETECTED:"
    echo "$SUBNET_CHANGES" | while read -r addr; do
        echo "     - $addr"
    done
    EXIT_CODE=1
fi

# Check for security group deletions
SG_DELETIONS=$(echo "$RESOURCE_CHANGES" | jq -r \
    '.[] | select(.type == "aws_security_group" and (.change.actions | contains(["delete"]) and (contains(["create"]) | not))) | .address')

if [[ -n "$SG_DELETIONS" ]]; then
    echo "  ⚠️  SECURITY GROUP DELETION DETECTED:"
    echo "$SG_DELETIONS" | while read -r addr; do
        echo "     - $addr"
    done
    EXIT_CODE=1
fi

echo ""
echo "=================================================="

if [[ $EXIT_CODE -eq 0 ]]; then
    if [[ $DELETE -eq 0 && $REPLACE -eq 0 ]]; then
        echo "✅ PLAN LOOKS SAFE: No destructive changes detected"
        echo "✅ Safe to proceed with apply"
    else
        echo "⚠️  WARNING: Plan contains deletions or replacements"
        echo "⚠️  Review carefully before applying"
    fi
else
    echo "❌ DANGER: Critical resource deletions or replacements detected!"
    echo "❌ DO NOT APPLY THIS PLAN"
    echo "❌ Review the changes above and ensure this is intentional"
fi

echo "=================================================="

exit $EXIT_CODE

