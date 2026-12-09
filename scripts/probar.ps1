# Prueba de humo del entorno desplegado. Ejecutar después de crear los usuarios de prueba.
param(
  [ValidateSet("dev", "qa", "prod")] [string]$Env = "dev",
  [string]$Password = "Transporte2026",
  [switch]$SoloLectura
)

$ErrorActionPreference = "Stop"
$root = Join-Path $PSScriptRoot ".."

function Get-TerraformOutput($Name) {
  $value = terraform -chdir="$root/envs/$Env" output -raw $Name
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($value)) {
    throw "No se pudo obtener la salida $Name de $Env."
  }
  $value
}

function Get-Token($Email) {
  $token = aws cognito-idp initiate-auth --region $region --auth-flow USER_PASSWORD_AUTH --client-id $client `
    --auth-parameters "USERNAME=$Email,PASSWORD=$Password" --query AuthenticationResult.IdToken --output text
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token) -or $token -eq "None") {
    throw "Cognito no devolvió un token para $Email."
  }
  $token
}

function Invoke-Check($Name, [int]$Expected, [hashtable]$Request) {
  try {
    $response = Invoke-WebRequest -UseBasicParsing @Request
    $status = [int]$response.StatusCode
  } catch {
    if ($null -eq $_.Exception.Response) { throw }
    $status = [int]$_.Exception.Response.StatusCode
  }
  if ($status -ne $Expected) {
    throw "$Name devolvió HTTP $status. Se esperaba HTTP $Expected."
  }
  Write-Host "OK HTTP $status  $Name"
  if ($status -lt 400) { $response }
}

$api = Get-TerraformOutput api_url
$web = Get-TerraformOutput web_url
Invoke-Check "Frontend" 200 @{ Uri = $web } | Out-Null
$public = Invoke-Check "GET /rutas sin sesión" 200 @{ Uri = "$api/rutas" }
$routes = $public.Content | ConvertFrom-Json
if ($null -eq $routes.PSObject.Properties["rutas"] -or $routes.rutas -isnot [array]) {
  throw "La API no devolvió una lista de rutas."
}
$routes.rutas | Select-Object rutaId, nombre, estado | Format-Table

if ($SoloLectura) {
  Write-Host "Prueba de solo lectura completada en $Env. Web: $web"
  return
}

if ($routes.rutas.Count -eq 0 -or -not $routes.rutas[0].rutaId) {
  throw "Se necesita una ruta para reportar un incidente. Usa -SoloLectura para verificar un entorno sin rutas."
}
$rutaId = $routes.rutas[0].rutaId
$client = Get-TerraformOutput user_pool_client_id
$region = (Get-TerraformOutput user_pool_id).Split("_")[0]
$body = @{
  rutaId = $rutaId
  tipo = "congestion"
  descripcion = "Incidente de prueba del despliegue"
  ubicacion = "Av. Larco"
} | ConvertTo-Json
$post = @{ Uri = "$api/incidentes"; Method = "Post"; ContentType = "application/json"; Body = $body }

Invoke-Check "POST /incidentes sin token" 401 $post
$post.Headers = @{ Authorization = Get-Token "pasajero.$Env@ejemplo.pe" }
Invoke-Check "POST /incidentes como pasajero" 403 $post
$post.Headers = @{ Authorization = Get-Token "conductor.$Env@ejemplo.pe" }
$response = Invoke-Check "POST /incidentes como conductor" 201 $post
$incident = $response.Content | ConvertFrom-Json
if (-not $incident.id -or $incident.notificado -ne $true) {
  throw "El incidente no tiene ID o la Lambda no confirmó el envío a SQS."
}
Write-Host "OK incidente enviado a SQS: $($incident.id)"

$uri = "$api/incidentes?ruta=$([uri]::EscapeDataString($rutaId))"
for ($attempt = 1; $attempt -le 5; $attempt++) {
  $response = Invoke-Check "GET /incidentes sin sesión" 200 @{ Uri = $uri }
  $incidents = $response.Content | ConvertFrom-Json
  if ($incidents.incidentes.id -contains $incident.id) {
    Write-Host "Prueba completada en $Env. Incidente: $($incident.id). Web: $web"
    return
  }
  if ($attempt -lt 5) { Start-Sleep -Seconds 1 }
}
throw "La consulta pública no mostró el incidente $($incident.id)."
