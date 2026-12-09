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

variable "github_branches" {
  description = "Ramas cuyos workflows pueden asumir el rol."
  type        = list(string)
  default     = ["main", "development"]
}

variable "github_allow_pull_requests" {
  description = "Permite asumir el rol desde workflows de pull requests (no aplica a forks: GitHub no les da token OIDC)."
  type        = bool
  default     = true
}
