$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
$name = 'shop-test-' + [Guid]::NewGuid().ToString('N')
$oldDb = $env:SHOP_TEST_DB
$oldPass = $env:POSTGRES_PASSWORD
$started = $false
try {
    $env:POSTGRES_PASSWORD = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
    docker run --rm -d --name $name -e POSTGRES_PASSWORD -e POSTGRES_DB=shop_test -p 127.0.0.1::5432 postgres:18-alpine
    if ($LASTEXITCODE) { throw 'PostgreSQL не запущен' }
    $started = $true
    $port = (docker port $name 5432/tcp).Split(':')[-1]
    foreach ($attempt in 1..60) {
        docker exec $name pg_isready -h 127.0.0.1 -U postgres -d shop_test -q
        if (!$LASTEXITCODE) { break }
        Start-Sleep -Seconds 1
    }
    $env:SHOP_TEST_DB = "Host=127.0.0.1;Port=$port;Database=shop_test;Username=postgres;Password=$env:POSTGRES_PASSWORD"
    dotnet test 'API and biznes.slnx' -c Release
    if ($LASTEXITCODE) { throw 'Тесты завершились с ошибкой' }
} finally {
    $env:SHOP_TEST_DB = $oldDb
    $env:POSTGRES_PASSWORD = $oldPass
    if ($started) { docker stop $name }
    Pop-Location
}
