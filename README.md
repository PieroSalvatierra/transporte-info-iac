# Transporte Info — aplicativo informativo de transporte en AWS (Terraform)

Aplicativo **informativo** sobre recorridos e incidentes del transporte urbano:

- **Pasajeros** consultan rutas, paraderos e incidentes **sin iniciar sesión**. Si inician sesión, guardan su *ruta de siempre* y reciben avisos por correo.
- **Conductores** inician sesión y **reportan incidentes** (accidente, congestión, desvío, obra…).
- **Empresas de transporte** inician sesión y **publican su información**: rutas, horarios, tarifas, paradas y estado.

Todo se despliega con Terraform en **tres entornos independientes: DEV, QA y PROD**.

![Arquitectura](docs/arquitectura-transporte.png)

> El diagrama editable está en `docs/arquitectura-transporte.excalidraw` (abrir en https://excalidraw.com) y en SVG.

## Cómo funciona

| # | Paso |
|---|------|
| 1 | El usuario abre la web: **WAF → CloudFront → S3** (sitio estático). |
| 2 | Quien quiere reportar o publicar inicia sesión en **Cognito** (grupos `pasajero`, `conductor`, `empresa`). |
| 3 | La web llama al **API Gateway** (HTTP API). Las rutas de consulta son públicas; el resto exige el token JWT de Cognito. |
| 4 | `consulta-lambda` lee rutas e incidentes de **DynamoDB** (y gestiona las rutas favoritas). |
| 5 | `empresa-lambda` guarda las rutas que publica la empresa (solo su dueña puede editarlas). |
| 6 | `incidentes-lambda` guarda el incidente en DynamoDB (con **TTL**) y publica un evento en **SQS**. |
| 7 | `notificador-lambda` lee SQS y publica en **SNS** con el atributo `ruta`; cada suscriptor solo recibe los avisos de sus rutas favoritas. |
| – | Si un mensaje falla 3 veces va a la **DLQ** y una alarma de **CloudWatch** avisa por SNS. |

Las Lambdas (runtime **Node.js 22**, `nodejs22.x`) corren en **subredes privadas de 2 zonas de disponibilidad** y llegan a DynamoDB (Gateway Endpoint), SQS y SNS (Interface Endpoints) sin salir a Internet. Los NAT Gateways se crean porque los pide el diagrama, aunque las Lambdas no los usan.

## Estructura

```
modules/transporte/   Módulo único con todos los recursos (red, DynamoDB, SQS/SNS, Cognito, API, Lambdas, CloudFront, WAF, alarmas)
envs/dev|qa|prod/     Un entorno = una carpeta, con su propio estado y valores
lambdas/src/          Código Node.js 22 de las 4 funciones (sin dependencias: usa el SDK incluido en Lambda)
frontend/             Web estática (index.html, app.js, styles.css); Terraform genera config.js con las URLs reales
scripts/              crear-usuarios y probar (PowerShell y bash)
tests/run.js          Pruebas de las Lambdas con AWS simulado (node tests/run.js)
bootstrap/            Bucket del estado remoto y rol OIDC de GitHub Actions (una vez por cuenta)
.github/workflows/    CI: formato, validate, pruebas y plan en los 3 entornos
docs/                 Diagrama, guía de evidencias (EVIDENCIAS.md) y estimación de costos (COSTOS.md)
```

| | DEV | QA | PROD |
|---|---|---|---|
| CIDR de la VPC | 10.0.0.0/16 | 10.1.0.0/16 | 10.2.0.0/16 |
| NAT Gateways | 1 (ahorro) | 2 (uno por zona) | 2 (uno por zona) |
| Límite del API | 50 rps | 500 rps | 2 000 rps |
| TTL de incidentes | 3 días | 7 días | 14 días |
| Retención de logs | 7 días | 14 días | 30 días |
| Datos de ejemplo | Sí | Sí | No |
| Costo estimado al mes ([detalle](docs/COSTOS.md)) | ≈ 67 USD | ≈ 104 USD | ≈ 110 USD |

Todos los recursos se llaman `transporte-info-<entorno>-…`, así que los tres entornos pueden convivir en la misma cuenta.

## Requisitos

- [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.11 (por el bloqueo nativo del estado en S3) y [AWS CLI v2](https://aws.amazon.com/cli/).
- Credenciales (o AWS CloudShell, que ya viene autenticado) y comprobar con `aws sts get-caller-identity`.
- **No hace falta Node.js ni npm** para desplegar (solo para correr `tests/run.js`).
- Región por defecto **us-east-2**, porque la cuenta de laboratorio bloquea us-east-1 con una SCP. Se cambia en `terraform.tfvars` (`region`).
- **WAF opcional** (`enable_waf`, por defecto `false`): el WAF de CloudFront solo existe en us-east-1. Si tu cuenta permite esa región, pon `region = "us-east-1"` y `enable_waf = true`.

## Despliegue (PowerShell)

Una sola vez por cuenta, crea el bucket del estado (y el rol de GitHub Actions) con `bootstrap/`; ver [Estado remoto y OIDC](#estado-remoto-de-terraform-s3). Después, en cada entorno:

```powershell
cd envs\dev          # o envs\qa, envs\prod
$ID = aws sts get-caller-identity --query Account --output text
terraform init -backend-config="bucket=transporte-info-tfstate-$ID"
terraform plan
terraform apply      # escribir "yes" (tarda ~10 min por CloudFront)
terraform output
```

Salidas útiles: `web_url` (la web), `api_url`, `login_url`, `account_id`.

El orden de promoción (dev → qa → prod con un plan guardado) y las capturas que pide la entrega están en [docs/EVIDENCIAS.md](docs/EVIDENCIAS.md).

### Usuarios de prueba

Cualquiera puede registrarse como pasajero desde la web. Los roles **conductor** y **empresa** solo los asigna un administrador:

```powershell
cd ..\..             # raíz del proyecto
.\scripts\crear-usuarios.ps1 -Env dev
```

Crea `pasajero.dev@ejemplo.pe`, `conductor.dev@ejemplo.pe` y `empresa.dev@ejemplo.pe` con la contraseña `Transporte2026`, o con la que pases en `-Password` (recomendado fuera de DEV; usa la misma en `probar.ps1`). En bash: `./scripts/crear-usuarios.sh dev`.

### Probar

1. **Web:** abre `web_url`. Verás las 3 rutas de ejemplo sin iniciar sesión. Entra con el conductor y reporta un incidente; entra con la empresa y publica una ruta.
2. **Línea de comandos** (queda como evidencia):

```powershell
.\scripts\probar.ps1 -Env dev      # bash: ./scripts/probar.sh dev
```

   Consulta pública → intento sin token (401) → el conductor reporta → el pasajero es rechazado (403) → el incidente aparece en la consulta pública.
3. **Avisos por correo:** con un pasajero real (correo verificado), en *Mis rutas* marca una ruta y guarda; confirma el correo de Amazon SNS. Cuando un conductor reporte un incidente en esa ruta llegará el aviso.

## Destruir (obligatorio para la entrega)

```powershell
cd envs\dev
terraform destroy    # escribir "yes"
```

Repite en cada entorno desplegado y guarda la captura de `Destroy complete! Resources: N destroyed.`

El bucket del estado y el rol de `bootstrap/` **no se destruyen** con los entornos (tienen `prevent_destroy`). Si también debes eliminarlos: destruye primero los tres entornos, quita el bloque `lifecycle { prevent_destroy = true }` de `bootstrap/main.tf`, vacía el bucket (incluidas las versiones antiguas, desde la consola de S3 con *Empty*) y ejecuta `terraform destroy` en `bootstrap/`.

- CloudFront tarda varios minutos en eliminarse.
- Las Lambdas en VPC dejan interfaces de red que AWS libera con retraso: si `destroy` falla con `DependencyViolation` (subred o grupo de seguridad), **espera 15–20 minutos y vuelve a ejecutar `terraform destroy`**.
- Verifica en la consola que no queden VPC, NAT Gateways, Elastic IPs, endpoints ni la distribución de CloudFront.

## Costos

Estimación mensual en us-east-2 con precios de AWS de diciembre de 2026 (detalle, supuestos y fuentes en [docs/COSTOS.md](docs/COSTOS.md)):

| Entorno | Fijo (24/7) | Consumo estimado | Total al mes | Por hora encendido |
|---|---:|---:|---:|---:|
| DEV (1 NAT) | 66,20 USD | 0,44 USD | ≈ 66,64 USD | ≈ 0,09 USD |
| QA (2 NAT) | 102,70 USD | 0,96 USD | ≈ 103,66 USD | ≈ 0,14 USD |
| PROD (2 NAT) | 102,70 USD | 6,85 USD | ≈ 109,55 USD | ≈ 0,14 USD |

- Más del 97 % es **costo fijo**: cada NAT Gateway (0,045 USD/h) con su IPv4 pública (0,005 USD/h) y los Interface Endpoints de SQS y SNS (0,01 USD/h por zona, 4 en total). Se cobra aunque no haya tráfico.
- Lo serverless (Lambda, API Gateway, DynamoDB on-demand, SQS, SNS, CloudFront, S3, Cognito hasta 10 000 MAU) cuesta centavos con el tráfico de un curso.
- Con `enable_nat_gateway = false` el total baja a ≈ 30 USD (DEV), ≈ 31 USD (QA) y ≈ 37 USD (PROD) sin cambiar el funcionamiento.
- **Despliega un entorno a la vez y destrúyelo al terminar.**

## Cambios y decisiones respecto al diagrama

- **WAF** protege el sitio web (CloudFront). El API se protege con el autorizador JWT de Cognito y límites de peticiones.
- **Sin Route 53**: se usa el dominio de CloudFront. Para un dominio propio habría que añadir la zona y un certificado.
- **NAT Gateways**: se mantienen como en el diagrama (`enable_nat_gateway = true`; DEV usa uno solo), aunque las Lambdas solo salen por los VPC Endpoints. Para ahorrar, pon `enable_nat_gateway = false` en `envs/<entorno>/main.tf`.
- **Datos de ejemplo**: DEV y QA cargan 3 rutas de demostración; PROD no (`demo_data = false`).
- **Inicio de sesión** con el flujo implícito de Cognito (simple para un curso). En producción real conviene *authorization code + PKCE*.
- **Avisos**: una suscripción de correo por usuario con política de filtro `ruta`. SNS exige que el usuario confirme su correo; si actualiza favoritos antes de confirmar, el filtro se aplica al confirmar la primera suscripción.
- **Listado de rutas** con `Scan` de DynamoDB: adecuado para un catálogo pequeño; para miles de rutas se usaría un índice por zona.
- Las Lambdas comparten un solo paquete y se diferencian por el *handler* (`consulta.handler`, …), cada una con su propio rol de **mínimo privilegio**.
- Correos de Cognito con el envío por defecto (límite de 50 al día).

## Estado del proyecto

| Parte | Qué se hizo |
|---|---|
| 1. Estado remoto y OIDC | `bootstrap/` con el bucket `transporte-info-tfstate-<cuenta>` (bloqueo nativo) y el rol `transporte-info-github-actions`, que acepta el `sub` clásico y el de IDs inmutables |
| 2. CI | `validate.yml`: formato, `validate`, pruebas de las Lambdas y `terraform plan` por OIDC en los 3 entornos |
| 3. Despliegue | DEV (99 recursos), QA (101) y PROD (98) desplegados y probados el 9-dic-2026 con `probar.ps1`, la web y los logs del notificador; después se destruyeron para no generar costos |
| 4. Costos y documentación | [docs/COSTOS.md](docs/COSTOS.md) y este README |

## Seguridad

Buckets privados con cifrado y solo TLS; acceso a S3 únicamente vía CloudFront (OAC); DynamoDB cifrada con recuperación a un punto en el tiempo; SQS cifrada; validación y limpieza de todas las entradas; la web escribe los datos con `textContent` (sin XSS); roles que no pueden elevarse (los grupos solo los asigna un administrador).

## Automatización con GitHub Actions

El workflow `.github/workflows/validate.yml` corre con cada push a `main` o `development`, en cada pull request hacia `main` y a mano (*workflow_dispatch*):

| Job | Qué hace | Necesita AWS |
|---|---|---|
| `terraform-validate` | `terraform fmt -check`, `init -backend=false` y `validate` en dev, qa y prod | No |
| `pruebas-lambdas` | `node tests/run.js` con Node.js 22 | No |
| `terraform-plan` | Entra a AWS por OIDC, inicia el backend S3 y ejecuta `terraform plan` en dev, qa y prod | Sí (rol de solo lectura) |

`terraform-plan` **solo corre si existen las variables** `AWS_ROLE_ARN` y `TF_STATE_BUCKET`. Sin ellas, se salta y el resto del CI sigue igual. El CI nunca ejecuta `apply`: el despliegue sigue siendo manual.

## Estado remoto de Terraform (S3)

Cada entorno guarda su estado en el mismo bucket, con una clave distinta:

| Entorno | Clave en el bucket |
|---|---|
| DEV | `transporte-info/dev/terraform.tfstate` |
| QA | `transporte-info/qa/terraform.tfstate` |
| PROD | `transporte-info/prod/terraform.tfstate` |

El bloqueo usa el **lockfile nativo de S3** (`use_lockfile = true`): mientras alguien ejecuta `plan` o `apply`, Terraform crea `terraform.tfstate.tflock` junto al estado y nadie más puede escribir. No hace falta tabla de DynamoDB. El bucket tiene versionado (se puede recuperar un estado anterior), cifrado, acceso público bloqueado, solo TLS y `prevent_destroy`.

### 1. Crear el bucket y el rol (una vez por cuenta)

```powershell
cd bootstrap
terraform init
terraform apply      # escribir "yes"
terraform output     # state_bucket y github_actions_role_arn
```

`bootstrap/` guarda su propio estado en local (`bootstrap/terraform.tfstate`). No lo borres: lo necesitas para cambiar o eliminar el bucket y el rol.

### 2. Pasar los entornos al estado remoto

En cada entorno (`envs\dev`, `envs\qa`, `envs\prod`):

```powershell
$ID = aws sts get-caller-identity --query Account --output text
terraform init -migrate-state -backend-config="bucket=transporte-info-tfstate-$ID"
```

Si ya tenías un `terraform.tfstate` local, Terraform pregunta si quieres copiarlo a S3: responde `yes`. Si el entorno no estaba desplegado, no hay nada que migrar. Para no escribir el bucket cada vez, guarda `bucket = "transporte-info-tfstate-<ID>"` en un archivo `backend.hcl` (ignorado por git) y usa `terraform init -backend-config=backend.hcl`.

### Estado local (plan B)

Si no puedes crear el bucket, crea en la carpeta del entorno un archivo `backend_override.tf` (ignorado por git) con:

```hcl
terraform {
  backend "local" {}
}
```

y ejecuta `terraform init -reconfigure`. Terraform usa el estado local como antes; borra el archivo para volver a S3.

## Autenticación de GitHub Actions con AWS (OIDC)

GitHub Actions obtiene **credenciales temporales** asumiendo un rol de IAM con su token OIDC. No se guardan claves de AWS en el repositorio ni en los secretos.

`bootstrap/` crea:

- El proveedor OIDC `token.actions.githubusercontent.com` (audiencia `sts.amazonaws.com`).
- El rol `transporte-info-github-actions`, que **solo** pueden asumir los workflows de `PieroSalvatierra/transporte-info-iac` (condición `StringLike` sobre el claim `sub`, en sus dos formatos: `repo:PieroSalvatierra/transporte-info-iac:*` y `repo:PieroSalvatierra@295412619/transporte-info-iac@1411375223:*`). Para restringirlo más, usa `github_subject_patterns` en `bootstrap/variables.tf`.
- Permisos del rol: `ReadOnlyAccess` (lo que necesita `plan`) y, en el bucket del estado, leer el estado y crear/borrar solo el `.tflock`. **No puede crear, modificar ni borrar recursos.**

### Configurar GitHub

En `Settings → Secrets and variables → Actions → Variables`, crea:

| Variable | Valor |
|---|---|
| `AWS_ROLE_ARN` | La salida `github_actions_role_arn` de `bootstrap` |
| `TF_STATE_BUCKET` | La salida `state_bucket` de `bootstrap` |
| `AWS_REGION` | `us-east-2` (opcional; es el valor por defecto) |

Haz un push a `development` o lanza el workflow a mano: el job `terraform-plan` muestra `aws sts get-caller-identity` con el rol asumido y el plan de cada entorno.

### Si falla con "Not authorized to perform sts:AssumeRoleWithWebIdentity"

AWS rechaza el token porque su claim `sub` no coincide con la política de confianza del rol. El job `terraform-plan` tiene un paso **Claims del token OIDC (diagnóstico)** que muestra el `sub` real que envía GitHub (nunca el token). Compáralo con:

```powershell
aws iam get-role --role-name transporte-info-github-actions --query Role.AssumeRolePolicyDocument
```

GitHub puede enviar el `sub` en dos formatos, y el rol acepta ambos:

| Formato | Ejemplo de `sub` |
|---|---|
| Clásico | `repo:PieroSalvatierra/transporte-info-iac:ref:refs/heads/main` |
| Con IDs inmutables (el que usa este repo) | `repo:PieroSalvatierra@295412619/transporte-info-iac@1411375223:ref:refs/heads/main` |

Los IDs (`295412619` del propietario y `1411375223` del repositorio) están en `github_owner_id` y `github_repository_id` de `bootstrap/variables.tf`. Si mueves el repositorio a otra cuenta o lo vuelves a crear, los IDs cambian: cópialos del `sub` que muestra el paso de diagnóstico y ejecuta `terraform apply` en `bootstrap/`. Si el `sub` tiene otro formato (plantilla personalizada), cópialo en `github_subject_patterns` dentro de `bootstrap/terraform.tfvars`.

### Si la cuenta de laboratorio no permite OIDC

Las cuentas de laboratorio suelen bloquear `iam:CreateOpenIDConnectProvider` o `iam:CreateRole`. Si `terraform apply` de `bootstrap/` falla por eso:

1. Pon `enable_github_oidc = false` en `bootstrap/terraform.tfvars` y vuelve a ejecutar `terraform apply`: se crea solo el bucket del estado.
2. No crees la variable `AWS_ROLE_ARN` en GitHub (o bórrala): el job `terraform-plan` se salta y el CI sigue validando y probando sin AWS.

Si la cuenta **ya tiene** el proveedor OIDC de GitHub (el error dice `EntityAlreadyExists`), pon `create_oidc_provider = false` para reutilizarlo.

Los pull requests que vienen de un fork no reciben token OIDC de GitHub, así que en ellos `terraform-plan` se salta.
