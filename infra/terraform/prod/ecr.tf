# Private image registries: one ECR repository per FlyNest image.

locals {
  # Seven application images, plus the daily data exporter built in T3.3.1.
  images = [
    "auth-service",
    "flight-service",
    "booking-service",
    "payment-service",
    "notification-service",
    "web",
    "data-generator",
    "exporter",
  ]
}

resource "aws_ecr_repository" "app" {
  for_each = toset(local.images)

  name                 = "${local.prefix}-ecr-${each.key}"
  image_tag_mutability = "IMMUTABLE" # a tag always points to the same image
  force_delete         = true        # teardown removes the images too, so destroy never gets stuck
  tags                 = { Name = "${local.prefix}-ecr-${each.key}" }

  image_scanning_configuration {
    scan_on_push = true # AWS scans every pushed image for known vulnerabilities
  }
}

# Keep only the newest 10 images in each repository, so storage cost stays near zero.
resource "aws_ecr_lifecycle_policy" "app" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
