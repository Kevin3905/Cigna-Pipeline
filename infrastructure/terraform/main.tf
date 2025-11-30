##############################################################################
# Main Terraform Configuration
# Golden VPC Module - New Version
##############################################################################

terraform {
  required_version = ">= 1.6.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  
  # Backend configuration loaded from backend.hcl
  backend "s3" {}
}

provider "aws" {
  region = var.aws_region
  
  default_tags {
    tags = {
      Environment = var.environment
      ManagedBy   = "Terraform"
      Project     = "FreightDirect"
    }
  }
}

##############################################################################
# Data Sources
##############################################################################

data "aws_availability_zones" "available" {
  state = "available"
}

##############################################################################
# VPC Module - NEW Golden VPC
##############################################################################

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.0.0"  # Use latest stable version
  
  name = "${var.environment}-freight-direct-vpc"
  cidr = var.vpc_cidr
  
  azs             = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  private_subnets = var.private_subnet_cidrs
  public_subnets  = var.public_subnet_cidrs
  
  # DNS
  enable_dns_hostnames = true
  enable_dns_support   = true
  
  # NAT Gateway (if needed - note migration script limitation)
  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = var.single_nat_gateway
  
  # VPC Flow Logs
  enable_flow_log                      = true
  create_flow_log_cloudwatch_iam_role  = true
  create_flow_log_cloudwatch_log_group = true
  
  # Tags
  tags = {
    Name        = "${var.environment}-freight-direct-vpc"
    Environment = var.environment
  }
  
  public_subnet_tags = {
    Type = "Public"
    "kubernetes.io/role/elb" = "1"
  }
  
  private_subnet_tags = {
    Type = "Private"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

##############################################################################
# Security Groups
##############################################################################

resource "aws_security_group" "application" {
  name_prefix = "${var.environment}-app-"
  description = "Application security group"
  vpc_id      = module.vpc.vpc_id
  
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS from anywhere"
  }
  
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP from anywhere"
  }
  
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }
  
  tags = {
    Name        = "${var.environment}-application-sg"
    Environment = var.environment
  }
  
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "database" {
  name_prefix = "${var.environment}-db-"
  description = "Database security group"
  vpc_id      = module.vpc.vpc_id
  
  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.application.id]
    description     = "PostgreSQL from application"
  }
  
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }
  
  tags = {
    Name        = "${var.environment}-database-sg"
    Environment = var.environment
  }
  
  lifecycle {
    create_before_destroy = true
  }
}

##############################################################################
# VPC Endpoints (Optional - for cost savings)
##############################################################################

resource "aws_vpc_endpoint" "s3" {
  count = var.create_vpc_endpoints ? 1 : 0
  
  vpc_id       = module.vpc.vpc_id
  service_name = "com.amazonaws.${var.aws_region}.s3"
  
  tags = {
    Name        = "${var.environment}-s3-endpoint"
    Environment = var.environment
  }
}

resource "aws_vpc_endpoint" "ecr_api" {
  count = var.create_vpc_endpoints ? 1 : 0
  
  vpc_id             = module.vpc.vpc_id
  service_name       = "com.amazonaws.${var.aws_region}.ecr.api"
  vpc_endpoint_type  = "Interface"
  subnet_ids         = module.vpc.private_subnets
  security_group_ids = [aws_security_group.application.id]
  
  private_dns_enabled = true
  
  tags = {
    Name        = "${var.environment}-ecr-api-endpoint"
    Environment = var.environment
  }
}

