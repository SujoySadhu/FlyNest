# The user Jenkins (on the laptop ops VM) uses to push and sign images in ECR (ADR-0019, ADR-0013, Q-03).
# It has the required permissions boundary and can only push to the FlyNest repositories.
# Its access key is created by scripts/setup-all.sh and kept outside Git (Runbook, section 5.5).
resource "aws_iam_user" "ci" {
  name                 = "${local.prefix}-ci"
  permissions_boundary = local.boundary_arn
  # The access key is made by scripts/setup-all.sh, not Terraform, so it never enters the state.
  # scripts/destroy-all.sh deletes that key before destroying the user. (force_destroy cannot be
  # used: it also calls iam:DeleteLoginProfile, which the trainee boundary refuses.)
  tags = { Name = "${local.prefix}-ci" }
}

resource "aws_iam_user_policy" "ci_ecr_push" {
  name = "${local.prefix}-policy-ci-ecr-push"
  user = aws_iam_user.ci.name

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
        # GetDownloadUrlForLayer and ListImages (T3.1.1): Cosign reads back the signature it stored
        # next to an image, to check it. Both are inside the trainee BOUNDARY.
        Sid    = "PushFlyNestImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:BatchGetImage",
          "ecr:DescribeImages",
          "ecr:GetDownloadUrlForLayer",
          "ecr:ListImages",
        ]
        Resource = [for repo in aws_ecr_repository.app : repo.arn]
      },
    ]
  })
}

output "ci_user_name" {
  value = aws_iam_user.ci.name
}
