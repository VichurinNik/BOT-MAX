# Разработка на Windows

Откройте решение в Visual Studio с поддержкой .NET 10 и ASP.NET. Нужен SDK для сборки net10.0, установленный Runtime 10 и PostgreSQL. Из каталога решения выполните команды PowerShell 7.4+. В примере база shop_dev и пользователь shop уже созданы отдельно.

```powershell
dotnet restore 'API and biznes.slnx'
dotnet tool restore
$env:ConnectionStrings__Shop = Read-Host 'Строка подключения к БД разработки' -MaskInput
$env:Owner__Password = Read-Host 'Пароль первого владельца' -MaskInput
dotnet ef database update --project Infrastructure --startup-project 'API and biznes.csproj'
dotnet run --project 'API and biznes.csproj'
```

Образец строки подключения — Host=127.0.0.1;Port=5432;Database=shop_dev;Username=shop;Password=YOUR_PASSWORD. Для F5 в Visual Studio выберите «Управление секретами пользователя» и добавьте ConnectionStrings:Shop и Owner:Password. Удалите пароль после создания владельца. Профиль разработки включает Migrate=true, поэтому указывайте только БД разработки. Настройки из .env загружает Docker Compose. dotnet run сам не читает .env.

Для разработки без локальной установки PostgreSQL запустите отдельный контейнер с портом на loopback.

```powershell
$env:POSTGRES_PASSWORD = Read-Host 'Пароль локальной базы' -MaskInput
docker run -d --name shop-dev -e POSTGRES_PASSWORD -e POSTGRES_USER=shop -e POSTGRES_DB=shop_dev -p 127.0.0.1:55432:5432 -v shop-dev-data:/var/lib/postgresql postgres:18-alpine
$env:ConnectionStrings__Shop = "Host=127.0.0.1;Port=55432;Database=shop_dev;Username=shop;Password=$env:POSTGRES_PASSWORD"
```

Для последующих запусков используйте docker start shop-dev. API в Compose и профиль Visual Studio по умолчанию используют один порт 5187. Одновременно включайте только один из них или измените API_PORT.

## Изменение схемы

```powershell
dotnet ef migrations add ChangeName --project Infrastructure --startup-project 'API and biznes.csproj'
dotnet ef migrations has-pending-model-changes --project Infrastructure --startup-project 'API and biznes.csproj'
```

Фабрика времени проектирования читает ConnectionStrings__Shop из окружения. Проверяйте целевую базу перед применением миграций.
