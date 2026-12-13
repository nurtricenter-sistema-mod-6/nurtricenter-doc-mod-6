# Genera el .env del sistema completo (infraestructura, gateway y 6 microservicios) con secretos
# aleatorios (S6, R-8).
#
# Ningún secreto se versiona: docker-compose.sistema.yml los lee de este único .env y falla si falta
# uno. El JWT y las credenciales de RabbitMQ son compartidos; cada base tiene su propia contraseña.
# También escribe el entorno de Postman con las claves demo (pruebas/postman/local.postman_environment.json).
# Para correr un servicio suelto desde su repo *-mod-6, ese repo tiene su propio .env.example.
#
# Uso (PowerShell 5.1 en Windows o 7 en cualquier SO):
#   pwsh -File scripts/generar-env.ps1            -> crea el .env si falta
#   pwsh -File scripts/generar-env.ps1 -Forzar    -> lo regenera
#
# Ojo: PostgreSQL, SQL Server y RabbitMQ fijan la contraseña al crear su volumen. Con -Forzar hay
# que recrear los volúmenes: docker compose -f docker-compose.sistema.yml down -v (borra los datos).
param([switch]$Forzar)

$ErrorActionPreference = "Stop"
$raiz = Split-Path -Parent $PSScriptRoot
$archivoEnv = Join-Path $raiz ".env"

# Alfanumérico: válido dentro de una URL amqp:// o postgresql://, de una cadena de conexión y
# de la política de complejidad de SQL Server (mayúscula, minúscula y dígito).
function Nueva-Clave([int]$Largo = 32) {
    $alfabeto = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789".ToCharArray()
    $generador = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    do {
        $bytes = New-Object byte[] $Largo
        $generador.GetBytes($bytes)
        $clave = -join ($bytes | ForEach-Object { $alfabeto[$_ % $alfabeto.Length] })
    } until ($clave -cmatch "[A-Z]" -and $clave -cmatch "[a-z]" -and $clave -match "[0-9]")
    return $clave
}

function Nuevo-Hex([int]$Bytes = 32) {
    $buffer = New-Object byte[] $Bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buffer)
    return -join ($buffer | ForEach-Object { $_.ToString("x2") })
}

# Si ya hay un .env y no se fuerza, se conservan sus valores y solo se agregan los que falten.
function Leer-Env([string]$Archivo) {
    $valores = @{}
    if (Test-Path $Archivo) {
        foreach ($linea in Get-Content $Archivo -Encoding UTF8) {
            if ($linea -match "^\s*([A-Z_][A-Z0-9_]*)\s*=\s*(.*?)\s*$") { $valores[$Matches[1]] = $Matches[2] }
        }
    }
    return $valores
}

$previo = if ($Forzar) { @{} } else { Leer-Env $archivoEnv }
function Valor([string]$Clave, [scriptblock]$Generar) {
    if ($previo.ContainsKey($Clave) -and $previo[$Clave]) { return $previo[$Clave] }
    return & $Generar
}

$compartidos = [ordered]@{
    JWT_SECRET        = Valor "JWT_SECRET" { Nuevo-Hex 32 }
    JWT_ISSUER        = "nurtricenter-gateway"
    JWT_AUDIENCE      = "nurtricenter-api"
    RABBITMQ_USER     = Valor "RABBITMQ_USER" { "nurtricenter" }
    RABBITMQ_PASSWORD = Valor "RABBITMQ_PASSWORD" { Nueva-Clave 32 }
}

# Una sola sección por bloque; los valores previos se conservan (Valor) salvo con -Forzar.
$secciones = [ordered]@{}
$secciones["Compartidos (JWT y RabbitMQ)"] = $compartidos

$gateway = [ordered]@{}
foreach ($usuario in "admin", "nutricionista", "paciente", "cocina", "repartidor") {
    $nombre = "CLAVE_" + $usuario.ToUpperInvariant()
    $gateway[$nombre] = Valor $nombre { Nueva-Clave 16 }
}
$gateway["PACIENTE_DEMO_ID"] = Valor "PACIENTE_DEMO_ID" { "" }
$gateway["LIMITE_LOGIN_POR_MINUTO"] = Valor "LIMITE_LOGIN_POR_MINUTO" { "60" }
$secciones["Gateway: usuarios demo y límites"] = $gateway

$bases = [ordered]@{}
foreach ($clave in "PACIENTES_DB_PASSWORD", "PLAN_NUTRICIONAL_DB_PASSWORD", "CONTRATOS_DB_PASSWORD",
                   "CATERING_DB_PASSWORD", "PRODUCCION_DB_PASSWORD", "LOGISTICA_DB_PASSWORD") {
    $bases[$clave] = Valor $clave { Nueva-Clave 32 }
}
$secciones["Contraseñas de las bases (una por servicio)"] = $bases

# Versión de la imagen de cada servicio en GHCR (la fija el release de cada repo; vacío = latest).
$tags = [ordered]@{}
foreach ($clave in "API_GATEWAY_TAG", "PACIENTES_EVALUACION_TAG", "PLAN_NUTRICIONAL_TAG", "CONTRATOS_FACTURACION_TAG",
                   "CATERING_TAG", "PRODUCCION_ALIMENTOS_TAG", "LOGISTICA_ENTREGA_TAG") {
    $tags[$clave] = Valor $clave { "latest" }
}
$secciones["Imágenes (tag por servicio)"] = $tags

if ((Test-Path $archivoEnv) -and $Forzar) { Write-Host "Regenerando .env (-Forzar)..." } else { Write-Host "Generando .env (se conservan los valores existentes)..." }
$lineas = @("# Sistema NUR-TRICENTER. Generado por scripts/generar-env.ps1 el $(Get-Date -Format 'yyyy-MM-dd HH:mm'). No se versiona (S6).")
foreach ($seccion in $secciones.GetEnumerator()) {
    $lineas += "# $($seccion.Key)"
    foreach ($par in $seccion.Value.GetEnumerator()) { $lineas += "$($par.Key)=$($par.Value)" }
}
# UTF-8 sin BOM: lo lee docker compose.
[System.IO.File]::WriteAllLines($archivoEnv, [string[]]$lineas, (New-Object System.Text.UTF8Encoding $false))
Write-Host "   + .env"

# Entorno de Postman con las claves demo y el usuario de RabbitMQ (no se versiona).
$plantilla = Join-Path $raiz "pruebas/postman/NUR-TRICENTER-Local.postman_environment.json"
$destino = Join-Path $raiz "pruebas/postman/local.postman_environment.json"
$entorno = Get-Content $plantilla -Raw -Encoding UTF8 | ConvertFrom-Json
$entorno.name = "NUR-TRICENTER Local"
$valoresGateway = Leer-Env $archivoEnv
foreach ($v in $entorno.values) {
    switch -Regex ($v.key) {
        "^rabbitmq_usuario$" { $v.value = $valoresGateway["RABBITMQ_USER"] }
        "^rabbitmq_password$" { $v.value = $valoresGateway["RABBITMQ_PASSWORD"] }
        "^clave_(.+)$" { $v.value = $valoresGateway["CLAVE_" + $Matches[1].ToUpperInvariant()] }
    }
}
[System.IO.File]::WriteAllText($destino, ($entorno | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding $false))
Write-Host "   + pruebas/postman/local.postman_environment.json"

Write-Host ""
Write-Host "Listo. Si las bases o RabbitMQ ya tenían volumen con otras contraseñas:"
Write-Host "   docker compose -f docker-compose.sistema.yml down -v   (borra los datos)"
