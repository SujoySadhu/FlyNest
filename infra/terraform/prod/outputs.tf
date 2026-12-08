# Values used by the next steps (server in T2.1.3) and shown after apply.

output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_id" {
  value = aws_subnet.public_a.id
}

output "app_security_group_id" {
  value = aws_security_group.app.id
}
