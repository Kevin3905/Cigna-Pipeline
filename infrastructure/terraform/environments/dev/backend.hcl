##############################################################################
# Terraform Backend Configuration - Development
##############################################################################

bucket         = "freight-direct-terraform-state"
key            = "dev/terraform.tfstate"
region         = "us-east-1"
encrypt        = true
dynamodb_table = "freight-direct-terraform-locks"

