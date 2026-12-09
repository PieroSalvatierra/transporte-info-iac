# Guía de evidencias para el PDF de entrega

El PDF debe llevar, con **fecha/hora visible** y **datos de la cuenta** (ID de cuenta y usuario/rol en la esquina superior derecha de la consola):

## Despliegue y promoción

### 1. Aplicar en dev

Confirma con la persona encargada de AWS que el bucket del estado está disponible y que migró el estado de los entornos que ya estaban desplegados. Comprueba que AWS CLI apunta a la cuenta del laboratorio. Desde la raíz del repositorio:

```powershell
aws sts get-caller-identity
$accountId = aws sts get-caller-identity --query Account --output text
terraform -chdir=envs/dev init "-backend-config=bucket=transporte-info-tfstate-$accountId"
terraform -chdir=envs/dev plan -out=.terraform/despliegue.tfplan
```

Revisa las altas, cambios y bajas en el plan. Si propone recrear recursos de un entorno ya desplegado, confirma primero que inicializaste con el estado correcto. Si el plan coincide con el cambio esperado:

```powershell
terraform -chdir=envs/dev apply .terraform/despliegue.tfplan
terraform -chdir=envs/dev output
```

### 2. Verificar dev y guardar evidencia

Guarda una contraseña temporal en `$password` en una sesión privada. El script de creación imprime esa contraseña, así que recoge las capturas después de crear los usuarios.

```powershell
.\scripts\crear-usuarios.ps1 -Env dev -Password $password
.\scripts\probar.ps1 -Env dev -Password $password
```

La prueba comprueba el frontend (200), la consulta pública (200), el rechazo sin sesión (401), el rechazo del pasajero (403), el reporte del conductor (201), el envío a SQS y la consulta pública del incidente recién creado. Guarda la salida del script y el ID del incidente.

Abre `web_url` en una ventana privada y captura la consulta pública. Inicia sesión como conductor, reporta un incidente y captura el resultado. Cierra sesión, ingresa como empresa y publica una ruta para verificar el formulario y su aparición en la consulta pública. Busca el ID de uno de los incidentes en el grupo de logs `/aws/lambda/transporte-info-dev-notificador` y captura el registro `aviso publicado`. Esto comprueba el procesamiento por el notificador después del envío a SQS. Conserva las capturas sin contraseñas ni tokens.

### 3. Promover a qa y prod

Después de aprobar las pruebas de dev, repite el plan, apply y las pruebas con `qa`, usando la misma revisión de Git y las rutas y usuarios de ese entorno. Con QA aprobado, revisa el plan de `prod` y confirma la ventana de despliegue con el responsable de producción. Una vez aplicado, verifica el frontend y la API pública sin generar registros de prueba:

```powershell
.\scripts\probar.ps1 -Env prod -SoloLectura
```

Producción tiene `demo_data = false`, por lo que la consulta puede devolver una lista vacía. Para cada entorno, registra el commit, la fecha y el resultado de cada comprobación junto a las capturas.

## 1. Cuenta y despliegue
- [ ] `aws sts get-caller-identity` (terminal): muestra Account y Arn.
- [ ] `terraform apply` terminado: `Apply complete! Resources: N added` + `terraform output`.
- [ ] Repetir por cada entorno desplegado (DEV, QA, PROD) o, como mínimo, `terraform plan` de cada carpeta.

## 2. Consola AWS (región us-east-2, ID de cuenta visible)
- [ ] VPC: subredes, NAT Gateways, Internet Gateway y **Endpoints** (DynamoDB, SQS, SNS) — o el *Resource map*.
- [ ] CloudFront (distribución) + S3 del frontend (+ WAF solo si `enable_waf = true`).
- [ ] Cognito: User pool, grupos (pasajero, conductor, empresa) y usuarios.
- [ ] API Gateway: rutas y autorizador JWT.
- [ ] Lambda: las 4 funciones (pestaña VPC y variables de entorno).
- [ ] DynamoDB: 3 tablas y los items de ejemplo (Explore items).
- [ ] SQS: cola y DLQ (redrive = 3). SNS: topics.
- [ ] IAM: los 4 roles. CloudWatch: log groups y alarmas.

## 3. Funcionamiento
- [ ] La web abierta en `web_url` mostrando rutas **sin iniciar sesión**.
- [ ] Inicio de sesión de conductor y reporte de un incidente.
- [ ] Inicio de sesión de empresa y ruta publicada.
- [ ] Salida de `scripts\probar.ps1` (200 público, 401 sin token, 201 conductor, 403 pasajero).
- [ ] Item del incidente en DynamoDB y logs de `notificador` en CloudWatch (y el correo de aviso, si lo configuraste).

## 4. Enlace y destrucción
- [ ] URL del repositorio con este README.md: `https://github.com/<usuario>/<repo>`
- [ ] `terraform destroy` terminado: `Destroy complete! Resources: N destroyed.` (por cada entorno).
- [ ] Consola mostrando que ya no existen VPC / NAT / CloudFront / tablas / Lambdas.

Consejo: incluye en cada captura la barra superior de la consola (ID de cuenta) y ordénalas como en esta lista.
