output "evp_instance_id" {
  description = "ID of the EVP EC2 instance"
  value       = aws_instance.evp.id
}

output "evp_public_ip" {
  description = "Public IPv4 address of the EVP EC2 instance"
  value       = aws_instance.evp.public_ip
}

output "evp_vpc_id" {
  description = "ID of the EVP VPC"
  value       = aws_vpc.evp.id
}
