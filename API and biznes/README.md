# SausageShop · API and biznes

Сервер производства под заказ для одного владельца. ASP.NET Core 10, EF Core, PostgreSQL. В этом решении находятся API и бизнес-логика. Для проверки не нужны MAX и мобильный клиент.

[Бот MAX](../SausageShop.MaxBot/README.md) · [Инструкция для покупателя](../SausageShop.MaxBot/docs/USER_SCENARIOS.md)

## Предварительные рецепты

[Раскладки и проверка единиц](catalog/Раскладки.md) · [Данные](catalog/recipes.json). Новый каталог пуст. Владелец добавляет товары и рецепты в разделе «Рецепты» приложения. Ранее введённые рецепты сохраняются.

## Прайс Сызрани

[12 позиций](catalog/Прайс.md) · [Данные каталога](catalog/syzran.json). Для явного импорта образцов задайте SHOP_CATALOG_FILE=/app/catalog/syzran.json и SHOP_RECIPE_FILE=/app/catalog/recipes.json перед миграцией. Если уже есть товары, импорт пропускается. Для запуска F5 автоматического наполнения нет. Для открытия сбора нужен действующий рецепт. Вес штуки нужен для заказа поштучно и лимита в штуках. Весовые товары можно заказать в граммах без веса штуки. [Заказ и доставка](docs/API.md#цены-и-доставка).

## Защищённый режим

Для проверки HTTPS, 2FA, зашифрованных резервных копий, мониторинга и входящего Webhook используйте [compose.secure.yaml](docs/SECURE_START.md). Быстрая проверка всего профиля на одноразовых данных — `./scripts/Test-Secure.ps1`. Результаты и ограничения описаны в [отчёте](docs/SECURITY.md).

## Упрощённый запуск для разработки в Docker Desktop

В PowerShell 7.4+ откройте папку решения. Для первого запуска на новой базе задайте данные в текущем сеансе. Сохраните пароль в менеджере паролей. Для POSTGRES_PASSWORD используйте отдельную случайную строку из латинских букв и цифр без разделителей строки подключения. Сохраните её для последующих запусков.

```powershell
$env:POSTGRES_PASSWORD = Read-Host 'Пароль PostgreSQL' -MaskInput
$env:APP_DB_PASSWORD = Read-Host 'Отдельный пароль роли API, минимум 32 символа' -MaskInput
$env:OWNER_PASSWORD = Read-Host 'Новый пароль owner' -MaskInput
docker compose up -d --build --wait
Invoke-RestMethod http://127.0.0.1:5187/health
```

Пароль owner должен содержать не менее 12 знаков, прописные и строчные латинские буквы, цифру и специальный символ. Создание происходит один раз. После первого запуска уберите OWNER_PASSWORD из конфигурации и удалите завершённый контейнер командой docker compose rm -f sausage-migrate. Сохраните оба пароля БД для следующих запусков. Можно использовать локальный .env по образцу .env.example. Никому не передавайте этот файл.

Вход через POST /api/v1/auth/login. Откройте [API Business.http](API%20Business.http) в Visual Studio или используйте [примеры PowerShell](docs/API.md). JSON OpenAPI доступен после авторизации по /openapi/v1.json.

Для остановки используйте `docker compose down` без удаления томов.

## Запуск в Visual Studio

Откройте [API and biznes.slnx](API%20and%20biznes.slnx), выберите одноимённый стартовый проект. Подключите отдельную БД по [инструкции](docs/DEVELOPMENT.md). F5 открывает проверку готовности. Успешный ответ 200 может быть пустым.

## Проверка

```powershell
./scripts/Test-Postgres.ps1
```

Скрипт поднимает временный PostgreSQL 18 на свободном порту, запускает Release-тесты и останавливает свой контейнер.

## Документация

- [Проверка безопасности и оставшиеся работы](docs/SECURITY.md)
- [Архитектура](docs/ARCHITECTURE.md) · [Модель данных](docs/DATABASE.md) · [Правила](docs/BUSINESS_RULES.md)
- [Вход](docs/AUTHENTICATION.md) · [API](docs/API.md) · [Интеграция MAX](docs/MAX_BOT_INTEGRATION.md)
- [Разработка](docs/DEVELOPMENT.md) · [Тесты](docs/TESTING.md) · [Развёртывание](docs/DEPLOYMENT.md)
- [План](docs/IMPLEMENTATION_PLAN.md) · [Журнал](docs/PROGRESS.md)

