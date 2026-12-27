# SausageShop.MaxBot

Бот принимает заказы в личных диалогах MAX. При желании можно подключить одну группу. [Личный режим](docs/DEPLOYMENT.md#личный-режим). Можно заказать продукцию поштучно, изменить состав, подтвердить заказ и просмотреть историю. Деньги принимаются при выдаче. Цены, рецепты и состояние заказа хранит сервер C#.

### Безопасная проверка без токена

В PowerShell 7.4+ из папки SausageShop.MaxBot при работающем Docker Desktop, с установленными .NET 10 и Python 3.13 с cryptography

```powershell
Set-Location '../API and biznes'
./scripts/Test-Secure.ps1
```

Сценарий поднимает собственные контейнеры, имитирует MAX, создаёт учебные заказы и удаляет временные данные. Для постоянного запуска сначала прочтите [инструкцию](docs/DEPLOYMENT.md). Реальное подключение требует собственного бота, проверки на тестовых аккаунтах.

| Что нужно сделать | Документация |
|---|---|
| Установить и запустить | [Установка](docs/INSTALLATION.md) · [Параметры](docs/CONFIGURATION.md) · [Docker](docs/DEPLOYMENT.md) |
| Подключить MAX | [Регистрация, права и режимы](docs/MAX_SETUP.md) · [Безопасность](docs/SECURITY.md) |
| Научить покупателя | [Сценарии](docs/USER_SCENARIOS.md) · [Команды](docs/COMMANDS.md) |
| Разобраться в системе | [Архитектура](docs/ARCHITECTURE.md) · [Контракт](docs/BACKEND_INTEGRATION.md) · [Уведомления](docs/NOTIFICATIONS.md) |
| Проверить запуск | [Проверки](docs/TESTING.md) · [Ошибки](docs/TROUBLESHOOTING.md) |
| Отследить работу | [План](docs/IMPLEMENTATION_PLAN.md) · [Журнал](docs/PROGRESS.md) |

