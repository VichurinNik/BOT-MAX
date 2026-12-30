#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Push-Location (Join-Path $PSScriptRoot '..')
$variables = 'SHOP_HOME','COMPOSE_PROJECT_NAME','MAX_GROUP_ID','COMPOSE_FILE','SHOP_PORT','WEBHOOK_PORT','BOT_MODE','MOCK_CAPTURE','OUTBOX_ENABLED','OUTBOX_POLL_INTERVAL'
$prior = @{}
foreach ($key in $variables) { $prior[$key] = [Environment]::GetEnvironmentVariable($key) }
$project = 'shopguard' + [Guid]::NewGuid().ToString('N')
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$target = Join-Path $temp $project
if (Test-Path -LiteralPath $target) { throw 'Папка теста занята' }
$started = $false
try {
    $env:COMPOSE_PROJECT_NAME=$project
    $env:SHOP_HOME=$target
    $env:COMPOSE_FILE='compose.secure.yaml'
    $env:SHOP_PORT='19443'
    $env:WEBHOOK_PORT='18443'
    $env:MAX_GROUP_ID='-100'
    $env:BOT_MODE='mock'
    $env:MOCK_CAPTURE='true'
    $env:OUTBOX_ENABLED='true'
    $env:OUTBOX_POLL_INTERVAL='0.5'
    docker build -t shop-ops-local ops
    python ops/prepare.py
    $started = $true
    docker compose up -d --build --wait --wait-timeout 180 sausage-maxbot
    docker compose up -d --no-build --no-deps --wait --wait-timeout 120 operations
    try { python ops/check.py } catch {
        docker compose logs --tail 60 sausage-maxbot sausage-api
        throw
    }
} finally {
    try {
        if ($started) { docker compose down -v }
        if ((Test-Path -LiteralPath $target) -and
            (Resolve-Path -LiteralPath $target).Path -eq [IO.Path]::Combine($temp,$project) -and
            (Get-Item -LiteralPath $target).LinkType -eq $null) {
            Remove-Item -LiteralPath $target -Recurse -Force
        }
    } finally {
        foreach ($key in $variables) { [Environment]::SetEnvironmentVariable($key,$prior[$key]) }
        Pop-Location
    }
}

