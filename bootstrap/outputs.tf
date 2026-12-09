output "state_bucket" {
  description = "Valor para TF_STATE_BUCKET y para terraform init -backend-config=\"bucket=...\"."
  value       = aws_s3_bucket.state.id
}

output "github_actions_role_arn" {
  description = "Valor para la variable AWS_ROLE_ARN de GitHub (vacío si enable_github_oidc = false)."
  value       = try(aws_iam_role.github_actions[0].arn, "")
}

output "region" {
  value = var.region
}
