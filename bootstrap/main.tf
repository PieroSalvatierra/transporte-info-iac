# ── Bootstrap: recursos compartidos por los 3 entornos ───────────────────────
# Se aplica UNA vez por cuenta, antes que envs/dev|qa|prod, y guarda su propio
# estado en local (bootstrap/terraform.tfstate, ignorado por git).
#
# Crea:
#   1. El bucket S3 del estado remoto (versionado, cifrado, privado, solo TLS).
#      El bloqueo usa el lockfile nativo de S3 (use_lockfile), sin DynamoDB.
#   2. (Opcional) El proveedor OIDC de GitHub y un rol IAM que GitHub Actions
#      asume para ejecutar `terraform plan`. Se apaga con enable_github_oidc = false
#      si la cuenta de laboratorio no permite crear proveedores OIDC ni roles IAM.
terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "transporte-info"
      Component = "bootstrap"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "${var.project}-tfstate-${local.account_id}"

  # El claim "sub" puede llegar en dos formatos, según la configuración de GitHub:
  #   clásico:          repo:PieroSalvatierra/transporte-info-iac:ref:refs/heads/main
  #   IDs inmutables:   repo:PieroSalvatierra@295412619/transporte-info-iac@1411375223:ref:refs/heads/main
  github_owner     = split("/", var.github_repository)[0]
  github_repo_name = split("/", var.github_repository)[1]
  github_repo_prefixes = concat(
    ["repo:${var.github_repository}"],
    var.github_owner_id != "" && var.github_repository_id != "" ? ["repo:${local.github_owner}@${var.github_owner_id}/${local.github_repo_name}@${var.github_repository_id}"] : []
  )

  # Desde qué workflows puede GitHub Actions asumir el rol (claim "sub").
  # Por defecto, cualquier workflow de este repositorio: el rol es de solo lectura.
  github_subjects = distinct(concat(
    length(var.github_subject_patterns) > 0 ? var.github_subject_patterns : [for p in local.github_repo_prefixes : "${p}:*"],
    flatten([for p in local.github_repo_prefixes : [for b in var.github_branches : "${p}:ref:refs/heads/${b}"]]),
    var.github_allow_pull_requests ? [for p in local.github_repo_prefixes : "${p}:pull_request"] : []
  ))
}

# ── 1. Bucket del estado remoto ──────────────────────────────────────────────
resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket

  # Borrar el bucket borraría el estado de todos los entornos.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "SoloTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# Las versiones antiguas del estado se borran a los 90 días.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "versiones-antiguas"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

# ── 2. OIDC de GitHub Actions (opcional) ─────────────────────────────────────
resource "aws_iam_openid_connect_provider" "github" {
  count = var.enable_github_oidc && var.create_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # AWS ya no valida esta huella para GitHub, pero la API la exige.
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

# Si la cuenta ya tiene el proveedor (solo puede haber uno por URL), se reutiliza.
data "aws_iam_openid_connect_provider" "github" {
  count = var.enable_github_oidc && !var.create_oidc_provider ? 1 : 0

  url = "https://token.actions.githubusercontent.com"
}

locals {
  # El que exista de los dos (o null si OIDC está apagado).
  oidc_provider_arn = one(concat(
    aws_iam_openid_connect_provider.github[*].arn,
    data.aws_iam_openid_connect_provider.github[*].arn
  ))
}

data "aws_iam_policy_document" "github_assume" {
  count = var.enable_github_oidc ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Solo este repositorio. StringLike admite comodines en el sub.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_subjects
    }
  }
}

resource "aws_iam_role" "github_actions" {
  count = var.enable_github_oidc ? 1 : 0

  name                 = "${var.project}-github-actions"
  description          = "GitHub Actions (${var.github_repository}) ejecuta terraform plan"
  assume_role_policy   = data.aws_iam_policy_document.github_assume[0].json
  max_session_duration = 3600
}

# `terraform plan` necesita leer todos los recursos del proyecto.
resource "aws_iam_role_policy_attachment" "github_readonly" {
  count = var.enable_github_oidc ? 1 : 0

  role       = aws_iam_role.github_actions[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Leer el estado y escribir/borrar solo el lockfile (.tflock) del plan.
resource "aws_iam_role_policy" "github_state" {
  count = var.enable_github_oidc ? 1 : 0

  name = "estado-terraform"
  role = aws_iam_role.github_actions[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListarBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.state.arn
      },
      {
        Sid      = "LeerEstado"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.state.arn}/${var.project}/*"
      },
      {
        Sid = "Lockfile"
        Effect = "Allow"

        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        
        Resource = "${aws_s3_bucket.state.arn}/${var.project}/*.tflock"
      }
    ]
  })
}
