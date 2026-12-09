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

output "ecr_repository_urls" {
  value = { for name, repo in aws_ecr_repository.app : name => repo.repository_url }
}

output "backup_bucket" {
  value = aws_s3_bucket.backup.bucket
}

output "instance_id" {
  value = aws_instance.app.id
}

output "public_ip" {
  value = aws_instance.app.public_ip
}
