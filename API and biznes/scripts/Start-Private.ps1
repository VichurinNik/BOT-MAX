#Requires -Version 7.4
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Push-Location (Join-Path $PSScriptRoot '..')
$prior=$env:SHOP_HOME
try {
    $env:SHOP_HOME=Join-Path $HOME 'SausageShopPrivate'
    if (!(Test-Path (Join-Path $env:SHOP_HOME 'max-token')) -or !(Get-Item (Join-Path $env:SHOP_HOME 'max-token')).Length) {throw 'Нет токена личного бота'}
    docker compose -p sausageshopprivate -f compose.secure.yaml -f compose.private.yaml up -d --build --wait --wait-timeout 180
} finally {
    $env:SHOP_HOME=$prior
    Pop-Location
}
