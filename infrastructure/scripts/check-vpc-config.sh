#!/bin/bash
set -euo pipefail

##############################################################################
# VPC Configuration Checker
# Validates VPC configuration before migration
##############################################################################

ENVIRONMENT="${1:-}"

if [[ -z "$ENVIRONMENT" ]]; then
    echo "❌ Error: Environment not specified"
    exit 1
fi

echo "🔍 Analyzing VPC Configuration: $ENVIRONMENT"
echo "=================================================="

# Get VPC
VPC_ID=$(aws ec2 describe-vpcs \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
    --query 'Vpcs[0].VpcId' \
    --output text)

if [[ -z "$VPC_ID" || "$VPC_ID" == "None" ]]; then
    echo "❌ No VPC found for environment: $ENVIRONMENT"
    exit 1
fi

echo "VPC ID: $VPC_ID"

# Count resources
SUBNET_COUNT=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=${VPC_ID}" --query 'Subnets | length(@)' --output text)
RT_COUNT=$(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=${VPC_ID}" --query 'RouteTables | length(@)' --output text)
SG_COUNT=$(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=${VPC_ID}" --query 'SecurityGroups | length(@)' --output text)
IGW_COUNT=$(aws ec2 describe-internet-gateways --filters "Name=attachment.vpc-id,Values=${VPC_ID}" --query 'InternetGateways | length(@)' --output text)
NAT_COUNT=$(aws ec2 describe-nat-gateways --filter "Name=vpc-id,Values=${VPC_ID}" "Name=state,Values=available" --query 'NatGateways | length(@)' --output text)

echo ""
echo "📊 Resource Inventory:"
echo "   Subnets:          $SUBNET_COUNT"
echo "   Route Tables:     $RT_COUNT"
echo "   Security Groups:  $SG_COUNT"
echo "   Internet Gateways: $IGW_COUNT"
echo "   NAT Gateways:     $NAT_COUNT"

# Output for GitHub Actions
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "count=${SUBNET_COUNT}" >> "$GITHUB_OUTPUT"
    echo "nat_count=${NAT_COUNT}" >> "$GITHUB_OUTPUT"
fi

echo ""
echo "✅ VPC configuration analyzed"

