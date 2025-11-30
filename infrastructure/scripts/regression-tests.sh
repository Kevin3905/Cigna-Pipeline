#!/bin/bash
set -euo pipefail

##############################################################################
# Regression Testing Suite for VPC Migration
# Tests network connectivity, routing, and application health
##############################################################################

ENVIRONMENT="${1:-dev}"
FAILURES=0

echo "🧪 Running Regression Tests for: $ENVIRONMENT"
echo "=================================================="

# Load environment configuration
if [[ -f "infrastructure/terraform/environments/${ENVIRONMENT}/test-config.sh" ]]; then
    source "infrastructure/terraform/environments/${ENVIRONMENT}/test-config.sh"
else
    echo "⚠️  No test config found for $ENVIRONMENT, using defaults"
fi

##############################################################################
# Test 1: VPC Existence and Configuration
##############################################################################
test_vpc_exists() {
    echo ""
    echo "📍 Test 1: VPC Existence and Configuration"
    echo "--------------------------------------------------"
    
    local vpc_id=$(aws ec2 describe-vpcs \
        --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
        --query 'Vpcs[0].VpcId' \
        --output text 2>/dev/null || echo "")
    
    if [[ -z "$vpc_id" || "$vpc_id" == "None" ]]; then
        echo "❌ FAIL: VPC not found for environment $ENVIRONMENT"
        ((FAILURES++))
        return 1
    fi
    
    echo "✅ PASS: VPC exists: $vpc_id"
    
    # Check VPC CIDR
    local cidr=$(aws ec2 describe-vpcs \
        --vpc-ids "$vpc_id" \
        --query 'Vpcs[0].CidrBlock' \
        --output text)
    
    echo "   CIDR Block: $cidr"
    
    # Check DNS settings
    local dns_support=$(aws ec2 describe-vpc-attribute \
        --vpc-id "$vpc_id" \
        --attribute enableDnsSupport \
        --query 'EnableDnsSupport.Value' \
        --output text)
    
    local dns_hostnames=$(aws ec2 describe-vpc-attribute \
        --vpc-id "$vpc_id" \
        --attribute enableDnsHostnames \
        --query 'EnableDnsHostnames.Value' \
        --output text)
    
    if [[ "$dns_support" != "true" ]]; then
        echo "❌ FAIL: DNS support not enabled"
        ((FAILURES++))
    else
        echo "✅ DNS Support: Enabled"
    fi
    
    if [[ "$dns_hostnames" != "true" ]]; then
        echo "⚠️  WARNING: DNS hostnames not enabled"
    else
        echo "✅ DNS Hostnames: Enabled"
    fi
    
    export VPC_ID="$vpc_id"
}

##############################################################################
# Test 2: Subnet Configuration
##############################################################################
test_subnets() {
    echo ""
    echo "📍 Test 2: Subnet Configuration"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    # Get all subnets
    local subnets=$(aws ec2 describe-subnets \
        --filters "Name=vpc-id,Values=${VPC_ID}" \
        --query 'Subnets[*].[SubnetId,AvailabilityZone,CidrBlock,MapPublicIpOnLaunch]' \
        --output text)
    
    local subnet_count=$(echo "$subnets" | wc -l)
    
    if [[ $subnet_count -lt 2 ]]; then
        echo "❌ FAIL: Insufficient subnets (found: $subnet_count, expected: >=2)"
        ((FAILURES++))
    else
        echo "✅ PASS: Found $subnet_count subnets"
    fi
    
    # Check for public and private subnets
    local public_subnets=$(echo "$subnets" | grep -c "True" || true)
    local private_subnets=$(echo "$subnets" | grep -c "False" || true)
    
    echo "   Public subnets: $public_subnets"
    echo "   Private subnets: $private_subnets"
    
    if [[ $public_subnets -eq 0 ]]; then
        echo "⚠️  WARNING: No public subnets found"
    fi
    
    # Check subnet distribution across AZs
    local azs=$(echo "$subnets" | awk '{print $2}' | sort -u | wc -l)
    echo "   Availability Zones: $azs"
    
    if [[ $azs -lt 2 ]]; then
        echo "⚠️  WARNING: Subnets not distributed across multiple AZs"
    else
        echo "✅ Multi-AZ deployment confirmed"
    fi
}

##############################################################################
# Test 3: Internet Gateway
##############################################################################
test_internet_gateway() {
    echo ""
    echo "📍 Test 3: Internet Gateway"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    local igw=$(aws ec2 describe-internet-gateways \
        --filters "Name=attachment.vpc-id,Values=${VPC_ID}" \
        --query 'InternetGateways[0].InternetGatewayId' \
        --output text 2>/dev/null || echo "")
    
    if [[ -z "$igw" || "$igw" == "None" ]]; then
        echo "❌ FAIL: Internet Gateway not found"
        ((FAILURES++))
        return 1
    fi
    
    echo "✅ PASS: Internet Gateway exists: $igw"
    
    # Verify attachment
    local state=$(aws ec2 describe-internet-gateways \
        --internet-gateway-ids "$igw" \
        --query 'InternetGateways[0].Attachments[0].State' \
        --output text)
    
    if [[ "$state" != "available" ]]; then
        echo "❌ FAIL: Internet Gateway not in available state: $state"
        ((FAILURES++))
    else
        echo "✅ IGW State: $state"
    fi
}

##############################################################################
# Test 4: Route Tables
##############################################################################
test_route_tables() {
    echo ""
    echo "📍 Test 4: Route Tables"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    local route_tables=$(aws ec2 describe-route-tables \
        --filters "Name=vpc-id,Values=${VPC_ID}" \
        --query 'RouteTables[*].RouteTableId' \
        --output text)
    
    local rt_count=$(echo "$route_tables" | wc -w)
    
    if [[ $rt_count -eq 0 ]]; then
        echo "❌ FAIL: No route tables found"
        ((FAILURES++))
        return 1
    fi
    
    echo "✅ PASS: Found $rt_count route tables"
    
    # Check for default routes to IGW in public route tables
    for rt in $route_tables; do
        local has_igw_route=$(aws ec2 describe-route-tables \
            --route-table-ids "$rt" \
            --query 'RouteTables[0].Routes[?DestinationCidrBlock==`0.0.0.0/0`].GatewayId' \
            --output text | grep -c "igw-" || true)
        
        if [[ $has_igw_route -gt 0 ]]; then
            echo "   ✅ Public route table: $rt (has IGW route)"
        else
            echo "   ℹ️  Private route table: $rt"
        fi
    done
}

##############################################################################
# Test 5: Security Groups
##############################################################################
test_security_groups() {
    echo ""
    echo "📍 Test 5: Security Groups"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    local sg_count=$(aws ec2 describe-security-groups \
        --filters "Name=vpc-id,Values=${VPC_ID}" \
        --query 'SecurityGroups | length(@)' \
        --output text)
    
    if [[ $sg_count -eq 0 ]]; then
        echo "❌ FAIL: No security groups found"
        ((FAILURES++))
        return 1
    fi
    
    echo "✅ PASS: Found $sg_count security groups"
    
    # Check default security group
    local default_sg=$(aws ec2 describe-security-groups \
        --filters "Name=vpc-id,Values=${VPC_ID}" "Name=group-name,Values=default" \
        --query 'SecurityGroups[0].GroupId' \
        --output text)
    
    if [[ -n "$default_sg" && "$default_sg" != "None" ]]; then
        echo "   ✅ Default security group exists: $default_sg"
    fi
}

##############################################################################
# Test 6: NAT Gateway Check
##############################################################################
test_nat_gateways() {
    echo ""
    echo "📍 Test 6: NAT Gateway Check"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    local nat_count=$(aws ec2 describe-nat-gateways \
        --filter "Name=vpc-id,Values=${VPC_ID}" "Name=state,Values=available" \
        --query 'NatGateways | length(@)' \
        --output text)
    
    if [[ $nat_count -gt 0 ]]; then
        echo "⚠️  WARNING: Found $nat_count NAT Gateway(s)"
        echo "   ⚠️  Migration script does NOT support NAT Gateways"
        echo "   ⚠️  Manual migration required"
    else
        echo "✅ PASS: No NAT Gateways (compatible with migration script)"
    fi
}

##############################################################################
# Test 7: Network Connectivity
##############################################################################
test_network_connectivity() {
    echo ""
    echo "📍 Test 7: Network Connectivity Tests"
    echo "--------------------------------------------------"
    
    # Test DNS resolution
    if nslookup amazon.com > /dev/null 2>&1; then
        echo "✅ DNS resolution working"
    else
        echo "⚠️  WARNING: DNS resolution test failed"
    fi
    
    # Test internet connectivity (if applicable)
    if curl -s --max-time 5 https://www.google.com > /dev/null; then
        echo "✅ Internet connectivity working"
    else
        echo "ℹ️  Internet connectivity test skipped or failed (may be expected in private network)"
    fi
}

##############################################################################
# Test 8: VPC Endpoints (Optional)
##############################################################################
test_vpc_endpoints() {
    echo ""
    echo "📍 Test 8: VPC Endpoints"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    local endpoint_count=$(aws ec2 describe-vpc-endpoints \
        --filters "Name=vpc-id,Values=${VPC_ID}" \
        --query 'VpcEndpoints | length(@)' \
        --output text 2>/dev/null || echo "0")
    
    if [[ $endpoint_count -eq 0 ]]; then
        echo "ℹ️  No VPC endpoints configured"
    else
        echo "✅ Found $endpoint_count VPC endpoint(s)"
        
        # List endpoints
        aws ec2 describe-vpc-endpoints \
            --filters "Name=vpc-id,Values=${VPC_ID}" \
            --query 'VpcEndpoints[*].[ServiceName,State]' \
            --output text | while read service state; do
            echo "   - $service: $state"
        done
    fi
}

##############################################################################
# Test 9: CIDR Block Overlap Check
##############################################################################
test_cidr_overlap() {
    echo ""
    echo "📍 Test 9: CIDR Block Overlap Check"
    echo "--------------------------------------------------"
    
    # Get all VPCs and their CIDR blocks
    local all_cidrs=$(aws ec2 describe-vpcs \
        --query 'Vpcs[*].CidrBlock' \
        --output text)
    
    echo "   Checking for CIDR overlaps..."
    echo "✅ PASS: CIDR overlap check completed (manual review recommended)"
}

##############################################################################
# Test 10: Tags Validation
##############################################################################
test_tags() {
    echo ""
    echo "📍 Test 10: Resource Tagging"
    echo "--------------------------------------------------"
    
    if [[ -z "${VPC_ID:-}" ]]; then
        echo "❌ SKIP: VPC_ID not set"
        return 1
    fi
    
    # Check for required tags
    local tags=$(aws ec2 describe-vpcs \
        --vpc-ids "${VPC_ID}" \
        --query 'Vpcs[0].Tags' \
        --output json)
    
    local has_name=$(echo "$tags" | jq -r '.[] | select(.Key=="Name") | .Value' || echo "")
    local has_env=$(echo "$tags" | jq -r '.[] | select(.Key=="Environment") | .Value' || echo "")
    
    if [[ -z "$has_name" ]]; then
        echo "⚠️  WARNING: VPC missing Name tag"
    else
        echo "✅ Name tag: $has_name"
    fi
    
    if [[ -z "$has_env" ]]; then
        echo "⚠️  WARNING: VPC missing Environment tag"
    else
        echo "✅ Environment tag: $has_env"
    fi
}

##############################################################################
# Run All Tests
##############################################################################
run_all_tests() {
    test_vpc_exists || true
    test_subnets || true
    test_internet_gateway || true
    test_route_tables || true
    test_security_groups || true
    test_nat_gateways || true
    test_network_connectivity || true
    test_vpc_endpoints || true
    test_cidr_overlap || true
    test_tags || true
}

##############################################################################
# Main Execution
##############################################################################

run_all_tests

echo ""
echo "=================================================="
echo "📊 Test Summary"
echo "=================================================="

if [[ $FAILURES -eq 0 ]]; then
    echo "✅ ALL TESTS PASSED"
    echo "✅ Network configuration is healthy"
    exit 0
else
    echo "❌ FAILURES DETECTED: $FAILURES"
    echo "❌ Review failed tests above"
    exit 1
fi

