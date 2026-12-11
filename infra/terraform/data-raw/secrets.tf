# Containers for secrets.
# Terraform creates and deletes each parameter (name, type, tags).
# The value is a write-only value: AWS stores it, but it never reaches Terraform plans or state.
# The Databricks token comes from the git-ignored secrets/databricks-token file when it exists
# (scripts/destroy-all.sh saves it there before a rebuild); otherwise a placeholder is stored
# and the real token is set once by hand with the AWS CLI.

locals {
  databricks_token_file = "${path.module}/../../../secrets/databricks-token"
}

resource "aws_ssm_parameter" "databricks_token" {
  name             = "/trainee-30259/flynest/databricks-token"
  description      = "Databricks access token. Never stored in Terraform state."
  type             = "SecureString" # encrypted with the AWS-managed key aws/ssm
  value_wo         = fileexists(local.databricks_token_file) ? trimspace(file(local.databricks_token_file)) : "placeholder-set-by-cli"
  value_wo_version = 1
  tags             = { Name = "trainee-30259-flynest-ssm-databricks-token" }

  # Changing only the description makes the AWS provider resend the value, which it cannot do for a
  # write-only value (AWS refuses it as empty). A new parameter gets the current description anyway.
  lifecycle {
    ignore_changes = [description]
  }
}
