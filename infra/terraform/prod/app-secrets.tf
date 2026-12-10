# Boxes for the PROD app secrets (ADR-0008, option D).
# Terraform creates and deletes each parameter. The real value is put in once by hand
# with the AWS CLI (Runbook, section 10), so it never reaches Terraform code, plans or state.
# The server reads them at bootstrap with its own role (scripts/bootstrap.sh, step 5).

locals {
  app_secrets = {
    app-env           = "App settings and passwords (the app.env file)"
    jwt-private-key   = "RSA key that auth-service signs tokens with"
    argocd-deploy-key = "Read-only GitHub deploy key Argo CD reads the repository with"
  }
}

resource "aws_ssm_parameter" "app" {
  for_each = local.app_secrets

  name             = "/trainee-30259/flynest/prod/${each.key}"
  description      = "${each.value}. Value set by hand with the AWS CLI, never in Terraform."
  type             = "SecureString" # encrypted with the AWS-managed key aws/ssm
  value_wo         = "placeholder-set-by-cli"
  value_wo_version = 1
  tags             = { Name = "${local.prefix}-ssm-prod-${each.key}" }
}
