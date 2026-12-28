variable "aws_region" {
  description = "AWS region where EVP infrastructure will be deployed"
  type        = string
  default     = "eu-west-3"
}

variable "ssh_allowed_cidr" {
  description = "Public IPv4 address allowed to connect to EC2 using SSH"
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_allowed_cidr, 0)) && endswith(var.ssh_allowed_cidr, "/32")
    error_message = "Provide a valid IPv4 address with a /32 mask."
  }
}
