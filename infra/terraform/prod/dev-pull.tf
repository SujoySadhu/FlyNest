# The user the DEV cluster (laptop VM) uses to pull images from ECR (ADR-0006).
# The VM is outside AWS, so it cannot use a role the way the PROD server does.
# It can only pull the FlyNest images. Its access key is created once by hand and kept
# outside Git, in secrets/dev/aws-ecr-pull (Runbook, section 2.7).
resource "aws_iam_user" "dev_pull" {
  name                 = "${local.prefix}-dev-pull"
  permissions_boundary = local.boundary_arn
  # The access key is made by scripts/setup-all.sh, not Terraform, so it never enters the state.
  # scripts/destroy-all.sh deletes that key before destroying the user. (force_destroy cannot be
  # used: it also calls iam:DeleteLoginProfile, which the trainee boundary refuses.)
  tags = { Name = "${local.prefix}-dev-pull" }
}

resource "aws_iam_user_policy" "dev_pull" {
  name = "${local.prefix}-policy-dev-ecr-pull"
  user = aws_iam_user.dev_pull.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Logging in to ECR cannot be limited to one repository.
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Sid    = "PullFlyNestImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchCheckLayerAvailability",
        ]
        Resource = [for repo in aws_ecr_repository.app : repo.arn]
      },
    ]
  })
}

output "dev_pull_user_name" {
  value = aws_iam_user.dev_pull.name
}
