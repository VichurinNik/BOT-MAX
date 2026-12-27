# Профиль разработки

Для запуска с HTTPS и резервированием используйте [защищённый профиль](SECURE_START.md).

Compose предназначен для одного хоста и одного экземпляра API. Используйте docker compose config -q для проверки без вывода секретов. Переменные указаны в .env.example. Для первой установки см. README. Для режима бота нужны BOT_KEY и BOT_CHAT_ID. Пока они не заданы, групповые уведомления не создаются.

API слушает только 127.0.0.1 на хосте. Перед публикацией настройте TLS на обратном прокси и разрешите снаружи только необходимые маршруты /api/v1. Не публикуйте /internal, /openapi и PostgreSQL. Для бота используйте [защищённый профиль](SECURE_START.md) с отдельной сетью и сервисом sausage-maxbot. Секреты храните вне репозитория. При каждом перезапуске контейнера API нужно войти заново.

## Обновление

1. Сделайте резервную копию и проверьте восстановление на отдельной БД.
2. Проверьте миграции и выполните docker compose up -d --build --wait. Отдельный процесс sausage-migrate применяет миграции, создаёт owner при первом запуске и обновляет пароль служебной роли shop_api. Веб-процесс получает только APP_DB_PASSWORD. Обязателен отдельный случайный пароль от 32 символов. Старый POSTGRES_PASSWORD оставьте прежним при обновлении существующего тома. Для новой установки нужен OWNER_PASSWORD. Храните все секреты отдельно. Используйте выделенный кластер PostgreSQL.
3. Проверьте docker compose ps, GET /health/ready и вход владельца. Проверяйте /api/v1/notifications/failed, если бот не доставляет уведомления.

## Резервное копирование

Пример для PowerShell 7.4+. Используйте отдельную защищённую папку, недоступную веб-серверу. Не включайте копии в Docker-контекст.

```powershell
$backup = Join-Path $HOME ("shop-" + (Get-Date -Format yyyyMMdd-HHmmss) + ".dump")
docker compose exec -T sausage-postgres pg_dump -U shop -d sausage -Fc -f /tmp/shop.dump
docker compose cp sausage-postgres:/tmp/shop.dump $backup
```

Проверяйте коды выхода каждого шага. Для проверки восстановления используйте новую пустую БД с уникальным именем.

```powershell
$restore = 'check_' + (Get-Date -Format yyyyMMddHHmmss)
docker compose cp $backup sausage-postgres:/tmp/check.dump
docker compose exec -T sausage-postgres createdb -U shop $restore
docker compose exec -T sausage-postgres pg_restore -U shop -d $restore --exit-on-error /tmp/check.dump
docker compose exec -T sausage-postgres psql -U shop -d $restore -c '\dt'
```

До приёма реальных заказов настройте ежедневный запуск резервирования в планировщике хоста, шифрование, копирование на другой носитель, контроль ошибок и срок хранения. Планировщик на компьютере пользователя автоматически не создаётся.
