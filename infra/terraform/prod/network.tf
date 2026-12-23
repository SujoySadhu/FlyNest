# Network for PROD (ADR-0004): one VPC with one public subnet.
# No NAT gateway, Elastic IP or load balancer; only ports 80 and 443 are open, to the office only.

# Who may open the website: the office's public address (T4.2.1). To allow another place, change
# this value and run "terraform apply" (Runbook 5.7).
variable "allowed_cidrs" {
  description = "Addresses that may reach ports 80 and 443 of PROD"
  type        = list(string)
  default     = ["103.197.206.34/32"]
}

resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16" # clear of k3s (10.42/10.43), Docker (172.17) and Vagrant (192.168.56)
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.prefix}-vpc-main" }
}

# A public subnet: the server gets a public IP from here, so no Elastic IP is needed.
resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = true
  tags                    = { Name = "${local.prefix}-subnet-public-a" }
}

# The door between the VPC and the internet.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.prefix}-igw-main" }
}

# Send all internet-bound traffic from the public subnet through the internet gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.prefix}-rtb-public" }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

# A private way from the VPC to S3 (T4.2.1): backups and image layers do not cross the internet.
# A gateway endpoint is free, and is the only endpoint type trainees may create.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.us-east-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id]
  tags              = { Name = "${local.prefix}-vpce-s3" }
}

# Security group for the PROD server: web traffic from the office in, nothing else.
# Rules are written inline: separate rule resources carry their own tags,
# and the trainee isolation policy refuses tagged security-group rules.
resource "aws_security_group" "app" {
  name        = "${local.prefix}-sg-app"
  description = "PROD server: HTTP (redirect) and HTTPS only; no SSH"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.prefix}-sg-app" }

  ingress {
    description = "HTTP, redirected to HTTPS"
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = var.allowed_cidrs
  }

  ingress {
    description = "HTTPS"
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = var.allowed_cidrs
  }

  # Outbound is open: the server pulls images from ECR, updates and reaches Session Manager.
  egress {
    description = "All outbound traffic"
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# AWS gives every VPC a default security group that allows traffic inside it.
# We take it over and leave it with no rules, so nothing can use it by accident.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.prefix}-sg-default" }
}
