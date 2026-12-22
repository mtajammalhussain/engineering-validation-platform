resource "aws_vpc" "evp" {
  cidr_block           = "10.40.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "evp-dev-vpc"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.evp.id
  cidr_block              = "10.40.1.0/24"
  availability_zone       = "eu-west-3a"
  map_public_ip_on_launch = true

  tags = {
    Name = "evp-dev-public-subnet"
  }
}

resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.evp.id
  cidr_block        = "10.40.2.0/24"
  availability_zone = "eu-west-3a"

  tags = {
    Name = "evp-dev-private-subnet"
  }
}

resource "aws_internet_gateway" "evp" {
  vpc_id = aws_vpc.evp.id

  tags = {
    Name = "evp-dev-igw"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.evp.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.evp.id
  }

  tags = {
    Name = "evp-dev-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.evp.id

  tags = {
    Name = "evp-dev-private-rt"
  }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

resource "aws_security_group" "app" {
  name        = "evp-dev-app-sg"
  description = "Security group for EVP application resources"
  vpc_id      = aws_vpc.evp.id

  tags = {
    Name = "evp-dev-app-sg"
  }
}

resource "aws_vpc_security_group_egress_rule" "app_outbound" {
  security_group_id = aws_security_group.app.id

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "-1"

  description = "Allow outbound IPv4 traffic"
}

resource "aws_key_pair" "evp" {
  key_name   = "evp-dev-mtajammalhussain"
  public_key = file(pathexpand("~/.ssh/evp_aws.pub"))

  tags = {
    Name = "evp-dev-ssh-key"
  }
}

resource "aws_vpc_security_group_ingress_rule" "app_ssh" {
  security_group_id = aws_security_group.app.id

  cidr_ipv4   = var.ssh_allowed_cidr
  ip_protocol = "tcp"
  from_port   = 22
  to_port     = 22

  description = "Allow SSH only from the authorized administrator IP"
}

resource "aws_instance" "evp" {
  ami           = "ami-0f0a630e30d950214"
  instance_type = "t3.medium"

  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  key_name                    = aws_key_pair.evp.key_name
  associate_public_ip_address = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = false
  }

  tags = {
    Name = "evp-dev-ec2"
  }
}
