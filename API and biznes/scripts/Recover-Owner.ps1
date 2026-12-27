#Requires -Version 7.4
# Только администратор выделенного хоста. Не выводить пароль в историю или аргументы.
$ErrorActionPreference = 'Stop'
if (!$env:SHOP_HOME -or $env:COMPOSE_FILE -ne 'compose.secure.yaml') { throw 'Выберите защищённый профиль' }
Push-Location (Join-Path $PSScriptRoot '..')
try {
    $first=Read-Host 'Новый пароль владельца' -MaskInput
    $second=Read-Host 'Повторите пароль' -MaskInput
    if (!$first -or $first -cne $second) { throw 'Пароли не совпали' }
    $first | docker compose run --rm --no-deps -T sausage-migrate --recover-owner
    if ($LASTEXITCODE) {throw 'Восстановление не выполнено'}
} finally {
    $first=$null
    $second=$null
    Pop-Location
}

