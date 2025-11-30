#!/bin/bash
set -euo pipefail

##############################################################################
# Post-Apply Validation Script
# Validates infrastructure after terraform apply
##############################################################################

ENVIRONMENT="${1:-dev}"

echo "✅ Running Post-Apply Validation for: $ENVIRONMENT"
echo "=================================================="

FAILURES=0

# Test 1: Verify state is consistent
echo ""
echo "Test 1: State Consistency Check"
echo "--------------------------------------------------"

cd infrastructure/terraform

terraform plan \
    -var-file="environments/${ENVIRONMENT}/terraform.tfvars" \
    -detailed-exitcode > /dev/null 2>&1

PLAN_EXIT=$?

if [[ $PLAN_EXIT -eq 0 ]]; then
    echo "✅ PASS: No drift detected, infrastructure matches state"
elif [[ $PLAN_EXIT -eq 2 ]]; then
    echo "⚠️  WARNING: Drift detected after apply"
    ((FAILURES++))
else
    echo "❌ FAIL: Terraform plan failed"
    ((FAILURES++))
fi

cd - > /dev/null

# Test 2: Check for tainted resources
echo ""
echo "Test 2: Tainted Resources Check"
echo "--------------------------------------------------"

cd infrastructure/terraform

TAINTED=$(terraform state list 2>/dev/null | grep -c "tainted" || true)

if [[ $TAINTED -eq 0 ]]; then
    echo "✅ PASS: No tainted resources"
else
    echo "❌ FAIL: Found $TAINTED tainted resource(s)"
    terraform state list | grep "tainted"
    ((FAILURES++))
fi

cd - > /dev/null

# Test 3: Validate outputs
echo ""
echo "Test 3: Terraform Outputs Validation"
echo "--------------------------------------------------"

cd infrastructure/terraform

if terraform output &>/dev/null; then
    echo "✅ PASS: Terraform outputs are accessible"
    echo ""
    echo "Key Outputs:"
    terraform output -json | jq -r 'to_entries[] | "  \(.key) = \(.value.value)"' | head -n 10
else
    echo "⚠️  WARNING: Could not retrieve terraform outputs"
fi

cd - > /dev/null

# Test 4: AWS Resource Validation
echo ""
echo "Test 4: AWS Resource Validation"
echo "--------------------------------------------------"

VPC_ID=$(aws ec2 describe-vpcs \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
    --query 'Vpcs[0].VpcId' \
    --output text 2>/dev/null || echo "")

if [[ -n "$VPC_ID" && "$VPC_ID" != "None" ]]; then
    echo "✅ PASS: VPC exists and is accessible"
    
    # Check VPC state
    VPC_STATE=$(aws ec2 describe-vpcs \
        --vpc-ids "$VPC_ID" \
        --query 'Vpcs[0].State' \
        --output text)
    
    if [[ "$VPC_STATE" == "available" ]]; then
        echo "✅ VPC State: available"
    else
        echo "❌ VPC State: $VPC_STATE (expected: available)"
        ((FAILURES++))
    fi
else
    echo "❌ FAIL: VPC not found"
    ((FAILURES++))
fi

echo ""
echo "=================================================="

if [[ $FAILURES -eq 0 ]]; then
    echo "✅ ALL POST-APPLY VALIDATIONS PASSED"
    exit 0
else
    echo "❌ POST-APPLY VALIDATION FAILURES: $FAILURES"
    exit 1
fi

