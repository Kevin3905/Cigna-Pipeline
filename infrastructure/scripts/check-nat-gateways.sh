#!/bin/bash
set -euo pipefail

##############################################################################
# NAT Gateway Detection Script
# Checks for NAT Gateways (migration script limitation)
##############################################################################

ENVIRONMENT="${1:-}"

if [[ -z "$ENVIRONMENT" ]]; then
    echo "❌ Error: Environment not specified"
    exit 1
fi

echo "🔍 Checking for NAT Gateways in: $ENVIRONMENT"
echo "=================================================="

# Get VPC ID for environment
VPC_ID=$(aws ec2 describe-vpcs \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
    --query 'Vpcs[0].VpcId' \
    --output text 2>/dev/null || echo "")

if [[ -z "$VPC_ID" || "$VPC_ID" == "None" ]]; then
    echo "⚠️  WARNING: No VPC found for environment: $ENVIRONMENT"
    echo "has_nat=unknown" >> "${GITHUB_OUTPUT:-/dev/null}"
    exit 0
fi

echo "VPC ID: $VPC_ID"

# Check for NAT Gateways
NAT_GATEWAYS=$(aws ec2 describe-nat-gateways \
    --filter "Name=vpc-id,Values=${VPC_ID}" \
    --query 'NatGateways[*].[NatGatewayId,State,SubnetId]' \
    --output text)

if [[ -z "$NAT_GATEWAYS" ]]; then
    echo "✅ No NAT Gateways found"
    echo "✅ Migration script is compatible with this VPC"
    echo "has_nat=false" >> "${GITHUB_OUTPUT:-/dev/null}"
    exit 0
else
    echo "❌ NAT GATEWAYS DETECTED:"
    echo "$NAT_GATEWAYS"
    echo ""
    echo "⚠️  ⚠️  ⚠️  CRITICAL WARNING ⚠️  ⚠️  ⚠️"
    echo ""
    echo "The migration script DOES NOT SUPPORT NAT Gateways!"
    echo ""
    echo "You have the following options:"
    echo "  1. Manually migrate the NAT Gateways"
    echo "  2. Remove NAT Gateways before migration"
    echo "  3. Modify the migration script to handle NAT Gateways"
    echo "  4. Contact the module maintainers for guidance"
    echo ""
    echo "DO NOT proceed with automated migration!"
    echo ""
    
    echo "has_nat=true" >> "${GITHUB_OUTPUT:-/dev/null}"
    exit 1
fi

