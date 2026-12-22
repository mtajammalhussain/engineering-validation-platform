provider "aws" {
  region  = var.aws_region
  profile = "liora-terraform"

  default_tags {
    tags = {
      Project     = "engineering-validation-platform"
      Environment = "dev"
      ManagedBy   = "Terraform"
    }
  }
}
