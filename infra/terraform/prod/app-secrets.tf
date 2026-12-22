# The PROD app secrets (ADR-0008, option D).
# Terraform reads each value from the git-ignored secrets/ folder and writes it as a write-only
# value: AWS stores it encrypted, but it never appears in Terraform plans or state.
# The server reads them at bootstrap with its own role (scripts/bootstrap.sh, step 5); the daily
# export reads the Databricks token when it runs (deploy/overlays/prod/daily-export.yaml).
# After changing a secret file, raise secrets_version by one so Terraform sends the new value.

locals {
  secrets_dir     = "${path.module}/../../../secrets"
  secrets_version = 2 # 2: EXPORT_DB_PASSWORD added (T4.2.1)
  app_secrets = {
    app-env = {
      description = "App settings and passwords (the app.env file)"
      file        = "prod/app.env"
    }
    jwt-private-key = {
      description = "RSA key that auth-service signs tokens with"
      file        = "prod/jwt-private.pem"
    }
    argocd-deploy-key = {
      description = "Read-only GitHub deploy key Argo CD reads the repository with"
      file        = "argocd/github-deploy-key"
    }
    databricks-token = {
      description = "Databricks token the daily export uses to upload files and start the job (T3.3.1)"
      file        = "databricks-token"
    }
  }
}

resource "aws_ssm_parameter" "app" {
  for_each = local.app_secrets

  name             = "/trainee-30259/flynest/prod/${each.key}"
  description      = "${each.value.description}. Set from the git-ignored secrets folder, never stored in Terraform state."
  type             = "SecureString" # encrypted with the AWS-managed key aws/ssm
  value_wo         = file("${local.secrets_dir}/${each.value.file}")
  value_wo_version = local.secrets_version
  tags             = { Name = "${local.prefix}-ssm-prod-${each.key}" }

  # Changing only the description makes the AWS provider resend the value, which it cannot do for a
  # write-only value (AWS refuses it as empty). A new parameter gets the current description anyway.
  lifecycle {
    ignore_changes = [description]
  }
}
