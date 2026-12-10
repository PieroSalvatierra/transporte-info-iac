# Estimación de costos mensuales (us-east-2)

Estimación del costo de cada entorno tal como está en `envs/<entorno>/main.tf` (con NAT Gateway, sin WAF), en la región **us-east-2 (Ohio)**.

- **Precios:** lista de precios pública de AWS (Price List API, archivos de us-east-2 publicados entre el 19-nov y el 8-dic-2026), consultada el **10-dic-2026**. Precios en USD, sin impuestos.
- **Mes:** 730 horas.
- **Consumo variable:** se calcula a precio de lista, **sin descontar** la capa gratuita de la cuenta (es una cota superior). La única excepción es Cognito, cuyo precio ya incluye 10 000 usuarios activos al mes (MAU) gratis.
- Referencia del despliegue real (9-dic-2026): DEV 99 recursos, QA 101 y PROD 98. Los tres se destruyeron el mismo día.

## Resumen

| Entorno | Costo fijo (24/7) | Consumo estimado | **Total al mes** | Costo por hora encendido |
|---|---:|---:|---:|---:|
| DEV | 66,20 | 0,44 | **≈ 66,64 USD** | ≈ 0,09 USD |
| QA | 102,70 | 0,96 | **≈ 103,66 USD** | ≈ 0,14 USD |
| PROD | 102,70 | 6,85 | **≈ 109,55 USD** | ≈ 0,14 USD |
| **Los tres** | 271,60 | 8,25 | **≈ 279,85 USD** | ≈ 0,37 USD |

**Conclusión:** más del 97 % del costo es **fijo** y se paga aunque nadie use la aplicación: los NAT Gateways, sus IPv4 públicas y los VPC Interface Endpoints. La parte serverless (Lambda, API Gateway, DynamoDB, SQS, SNS, CloudFront, S3) cuesta centavos con este tráfico. Por eso los entornos se destruyen después de cada prueba: una demostración de 3 horas en DEV cuesta unos 0,27 USD.

## Precios unitarios usados (us-east-2)

| Servicio | Concepto | Precio |
|---|---|---|
| NAT Gateway | Hora | 0,045 USD/h |
| NAT Gateway | Datos procesados | 0,045 USD/GB |
| IPv4 pública (Elastic IP del NAT) | Hora | 0,005 USD/h |
| VPC Interface Endpoint (SQS, SNS) | Hora por zona de disponibilidad | 0,01 USD/h |
| VPC Interface Endpoint | Datos procesados | 0,01 USD/GB |
| VPC Gateway Endpoint (DynamoDB) | — | Gratis |
| Lambda (x86) | Solicitudes | 0,20 USD por millón |
| Lambda (x86) | Cómputo | 0,0000166667 USD por GB-s |
| API Gateway HTTP API | Solicitudes (primeros 300 M) | 1,00 USD por millón |
| DynamoDB on-demand | Lectura / escritura | 0,125 / 0,625 USD por millón de unidades |
| DynamoDB | Almacenamiento / PITR | 0,25 / 0,20 USD por GB-mes (25 GB gratis de almacenamiento) |
| SQS estándar | Solicitudes | 0,40 USD por millón |
| SNS estándar | Publicaciones | 0,50 USD por millón (1 M gratis) |
| SNS | Correos | 2,00 USD por 100 000 (1 000 gratis) |
| CloudFront (EE. UU.) | Transferencia a Internet | 0,085 USD/GB (1 TB gratis al mes) |
| CloudFront | Solicitudes HTTPS | 0,01 USD por 10 000 (10 M gratis al mes) |
| S3 Standard | Almacenamiento | 0,023 USD por GB-mes |
| S3 | GET / PUT | 0,0004 / 0,005 USD por 1 000 |
| CloudWatch Logs | Ingesta / almacenamiento | 0,50 USD/GB / 0,03 USD por GB-mes |
| CloudWatch | Alarma estándar | 0,10 USD por alarma al mes |
| Cognito Essentials | Usuario activo al mes (MAU) | 0,015 USD, primeros 10 000 MAU gratis |
| WAF (solo si `enable_waf = true`, us-east-1) | Web ACL / regla / solicitudes | 5 USD/mes, 1 USD por regla/mes, 0,60 USD por millón |

## Costo fijo por entorno

Se paga desde el `terraform apply` hasta el `terraform destroy`, haya tráfico o no.

| Recurso | Cantidad | DEV | QA | PROD |
|---|---|---:|---:|---:|
| NAT Gateway | DEV 1, QA y PROD 2 | 32,85 | 65,70 | 65,70 |
| IPv4 pública de cada NAT | DEV 1, QA y PROD 2 | 3,65 | 7,30 | 7,30 |
| Interface Endpoints SQS y SNS | 2 endpoints × 2 zonas | 29,20 | 29,20 | 29,20 |
| Alarmas de CloudWatch | 5 (DLQ + errores de 4 Lambdas) | 0,50 | 0,50 | 0,50 |
| **Total fijo** | | **66,20** | **102,70** | **102,70** |

Las Lambdas no salen por el NAT (su grupo de seguridad solo permite los VPC Endpoints), así que el NAT no procesa datos: solo se paga la hora.

## Consumo variable (supuestos de tráfico)

| Supuesto al mes | DEV | QA | PROD |
|---|---:|---:|---:|
| Llamadas al API | 20 000 | 100 000 | 1 000 000 |
| Incidentes reportados | 200 | 1 000 | 10 000 |
| Usuarios activos (MAU) | 20 | 50 | 5 000 |
| Correos de aviso | 0 | 500 | 50 000 |
| CloudFront: GB servidos / solicitudes | 1 / 20 000 | 3 / 100 000 | 20 / 500 000 |
| Logs ingeridos | 0,05 GB | 0,2 GB | 2 GB |

Cada invocación de Lambda se estima en 200 ms con 256 MB. Cada consulta lee unas 2 unidades de DynamoDB y cada incidente escribe 3. Con la cola vacía, los lectores de SQS de Lambda hacen unas 657 000 solicitudes `ReceiveMessage` al mes por entorno (long polling), por eso SQS cuesta lo mismo en DEV que en PROD.

| Servicio | DEV | QA | PROD |
|---|---:|---:|---:|
| Lambda | 0,02 | 0,10 | 1,04 |
| API Gateway (HTTP API) | 0,02 | 0,10 | 1,00 |
| DynamoDB | 0,01 | 0,03 | 0,27 |
| SQS | 0,26 | 0,26 | 0,27 |
| SNS | 0,00 | 0,00 | 0,99 |
| CloudFront | 0,11 | 0,35 | 2,20 |
| S3 (frontend) | 0,00 | 0,00 | 0,02 |
| CloudWatch Logs | 0,03 | 0,11 | 1,06 |
| Cognito | 0,00 | 0,00 | 0,00 |
| **Total variable** | **0,44** | **0,96** | **6,85** |

Con la capa gratuita de la cuenta (1 M de solicitudes y 400 000 GB-s de Lambda, 1 TB de CloudFront, 1 M de solicitudes de SQS, 10 alarmas, 5 GB de logs…) casi todo el consumo variable baja a 0. Lo que **no** cubre ninguna capa gratuita es el costo fijo.

Cognito empieza a cobrar a partir de 10 000 MAU: con 20 000 usuarios activos al mes, PROD sumaría unos 150 USD.

## Cómo reducir el costo

| Cambio | DEV | QA | PROD | Impacto |
|---|---:|---:|---:|---|
| Tal como está (con NAT, según el diagrama) | 66,64 | 103,66 | 109,55 | — |
| `enable_nat_gateway = false` en `envs/<entorno>/main.tf` | 30,14 | 30,66 | 36,55 | Ninguno: las Lambdas ya no usan el NAT |
| Además, sacar las Lambdas de la VPC (sin Interface Endpoints) | ≈ 0,94 | ≈ 1,46 | ≈ 7,35 | Cambia la arquitectura del diagrama |
| Encender el entorno solo para probar y destruirlo | ≈ 0,09 USD/h | ≈ 0,14 USD/h | ≈ 0,14 USD/h | Es lo que hace el equipo |

Activar el WAF (`enable_waf = true`, solo en us-east-1) añade unos 7 USD al mes por entorno (1 web ACL + 2 reglas) más 0,60 USD por millón de solicitudes.

## Recursos fuera de los entornos

`bootstrap/` (bucket del estado y rol de GitHub Actions) cuesta centavos: el estado ocupa unos KB en S3 y el rol de IAM y el proveedor OIDC son gratis.

## Cómo verificar

- Calculadora oficial: https://calculator.aws/ (región US East (Ohio)).
- Páginas de precios: [VPC/NAT](https://aws.amazon.com/vpc/pricing/), [PrivateLink](https://aws.amazon.com/privatelink/pricing/), [Lambda](https://aws.amazon.com/lambda/pricing/), [API Gateway](https://aws.amazon.com/api-gateway/pricing/), [DynamoDB](https://aws.amazon.com/dynamodb/pricing/on-demand/), [Cognito](https://aws.amazon.com/cognito/pricing/), [SQS](https://aws.amazon.com/sqs/pricing/), [SNS](https://aws.amazon.com/sns/pricing/), [S3](https://aws.amazon.com/s3/pricing/), [CloudFront](https://aws.amazon.com/cloudfront/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/).
- Costo real en la cuenta: consola de AWS → **Billing and Cost Management → Cost Explorer**, filtrando por la etiqueta `Project = transporte-info` y agrupando por `Environment` (las etiquetas de costos deben estar activadas en *Cost allocation tags*).
