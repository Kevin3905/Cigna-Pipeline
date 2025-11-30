##############################################################################
# Development Environment Variables
##############################################################################

environment = "dev"
aws_region  = "us-east-1"

# VPC Configuration
vpc_cidr = "10.0.0.0/16"

private_subnet_cidrs = [
  "10.0.1.0/24",
  "10.0.2.0/24",
]

public_subnet_cidrs = [
  "10.0.101.0/24",
  "10.0.102.0/24",
]

# High Availability
az_count = 2

# NAT Gateway - DISABLED for migration compatibility
# WARNING: Migration script does not support NAT Gateways
enable_nat_gateway = false
single_nat_gateway = false

# VPC Endpoints for cost savings
create_vpc_endpoints = true

# Additional tags
tags = {
  CostCenter = "Engineering"
  Owner      = "DevOps"
}

