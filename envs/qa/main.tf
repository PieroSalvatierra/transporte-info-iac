terraform {
  required_version = ">= 1.11.0" # use_lockfile (bloqueo nativo en S3) es estable desde 1.11

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  # Estado remoto en S3 con bloqueo nativo (archivo .tflock, sin DynamoDB).
  # El bucket se crea con bootstrap/ y se pasa al iniciar, para no escribir aquí
  # el ID de la cuenta:
  #   terraform init -backend-config="bucket=transporte-info-tfstate-<ID-de-cuenta>"
  # Para trabajar con estado local, ver "Estado local (plan B)" en el README.
  backend "s3" {
    key          = "transporte-info/qa/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  # Región permitida por la cuenta (la SCP de la organización bloquea us-east-1).
  region = var.region

  default_tags {
    tags = {
      Project     = "transporte-info"
      Environment = "qa"
      ManagedBy   = "terraform"
    }
  }
}

module "transporte" {
  source = "../../modules/transporte"

  environment = "qa"

  # Red (cada entorno usa un rango distinto)
  vpc_cidr             = "10.1.0.0/16"
  public_subnet_cidrs  = ["10.1.1.0/24", "10.1.2.0/24"]
  private_subnet_cidrs = ["10.1.11.0/24", "10.1.12.0/24"]
  enable_nat_gateway   = true # lo exige el diagrama de arquitectura
  single_nat_gateway   = false

  # Aplicación
  incident_ttl_days = 7
  demo_data         = true

  # API / seguridad / observabilidad
  api_throttling_rate_limit  = 500
  api_throttling_burst_limit = 1000
  enable_waf                 = var.enable_waf
  log_retention_days         = 14
  alarm_email                = var.alarm_email

  lambda_source_root   = "${path.root}/../../lambdas"
  frontend_source_root = "${path.root}/../../frontend"
}
