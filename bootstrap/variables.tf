variable "region" {
  type    = string
  default = "us-east-2"
}

variable "project" {
  description = "Prefijo de los nombres. El bucket queda como <project>-tfstate-<id-de-cuenta>."
  type        = string
  default     = "transporte-info"
}

variable "enable_github_oidc" {
  description = "Crea el rol IAM para GitHub Actions por OIDC. Pon false si la cuenta no permite crear roles IAM o proveedores OIDC."
  type        = bool
  default     = true
}

variable "create_oidc_provider" {
  description = "true = crea el proveedor OIDC de GitHub. false = reutiliza el que ya exista en la cuenta (solo puede haber uno)."
  type        = bool
  default     = true
}

variable "github_repository" {
  description = "Repositorio autorizado, en formato propietario/nombre."
  type        = string
  default     = "PieroSalvatierra/transporte-info-iac"
}

variable "github_owner_id" {
  description = "ID numérico del propietario del repo en GitHub. Con el formato de sub con IDs inmutables, GitHub envía \"repo:<propietario>@<id>/<repo>@<id>:...\". Vacío = solo el formato clásico."
  type        = string
  default     = "295412619"
}

variable "github_repository_id" {
  description = "ID numérico del repositorio en GitHub (ver github_owner_id)."
  type        = string
  default     = "1411375223"
}

variable "github_subject_patterns" {
  description = <<-EOT
    Valores aceptados del claim "sub" del token OIDC (admiten * y ?). Vacío =
    cualquier workflow de github_repository, en los dos formatos de sub:
    "repo:<propietario>/<repo>:*" y, si hay IDs, "repo:<propietario>@<id>/<repo>@<id>:*".
    Cubre ramas, pull requests y environments. Si el repositorio usa una plantilla
    de "sub" personalizada, copia aquí el sub que muestra el paso de diagnóstico
    del CI. Para restringir a una rama, pon solo esa, por ejemplo
    ["repo:PieroSalvatierra/transporte-info-iac:ref:refs/heads/main"].
  EOT
  type        = list(string)
  default     = []
}

variable "github_branches" {
  description = "Ramas cuyos workflows pueden asumir el rol (se suman a github_subject_patterns)."
  type        = list(string)
  default     = []
}

variable "github_allow_pull_requests" {
  description = "Añade el sub de pull requests (\"repo:<repo>:pull_request\"). Solo hace falta si github_subject_patterns no usa el comodín."
  type        = bool
  default     = false
}
