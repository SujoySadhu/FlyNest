# Containers for secrets.
# Terraform creates and deletes each parameter (name, type, tags).
# The real value is set once by hand with the AWS CLI, so it never reaches
# Terraform code, plan files or state. Destroy works without knowing it.

resource "aws_ssm_parameter" "databricks_token" {
  name             = "/trainee-30259/flynest/databricks-token"
  description      = "Databricks access token. Value set by hand with the AWS CLI, never in Terraform."
  type             = "SecureString" # encrypted with the AWS-managed key aws/ssm
  value_wo         = "placeholder-set-by-cli"
  value_wo_version = 1
  tags             = { Name = "trainee-30259-flynest-ssm-databricks-token" }
}
