# Защищённый запуск

1. Откройте PowerShell 7.4+ в каталоге API and biznes. Установите Docker Desktop с Linux-контейнерами и Python с cryptography. Для чистой установки выполните шаги [подготовки профиля](../../API%20and%20biznes/docs/SECURE_START.md). Задайте SHOP_HOME вне исходников и сохраните ключи в защищённом месте.
2. Если установка существовала до обновления бота, сделайте проверенную копию базы. Перед заменой остановите прежний gateway через старый Compose. Убедитесь, что обработка старым сервисом прекращена. Добавьте недостающие файлы без замены прежних секретов.
   
```powershell
python -c "import os,secrets,pathlib; p=pathlib.Path(os.environ['SHOP_HOME']); assert (p/'bot').is_file(); [(p/n).open('xb').write(v) for n,v in [('callback',secrets.token_hex(32).encode()),('max-token',b'')] if not (p/n).exists()]"
```

3. Используйте тот же COMPOSE_PROJECT_NAME и SHOP_HOME для обновления. В отдельной учебной установке с пустым max-token можно запустить симулятор

```powershell
$env:COMPOSE_FILE='compose.secure.yaml'
$env:BOT_MODE='mock'
$env:OUTBOX_ENABLED='true'
docker compose up -d --build --wait
docker compose ps -a
docker compose logs --tail 40 sausage-maxbot
```

4. Для наружного сервиса выберите webhook и выполните [настройку MAX](MAX_SETUP.md). Переменные PIN_ANNOUNCEMENTS, NOTIFY_PRODUCTION и NOTIFY_DELIVERED включайте по желанию. После изменения ключей пересоздайте затронутые контейнеры. Порт приёмника по умолчанию опубликован только на 127.0.0.1.
5. Сервис operations проверяет HTTPS-готовность бота, состояние API и накопившиеся уведомления. Проверяйте alerts/events.log и /api/v1/notifications/failed от имени владельца. Сверяйте сообщения с личным тестовым диалогом.

При штатной остановке выполните `docker compose down` без удаления томов. Старый клиент приложения не понимает новые поля. До отката оцените совместимость миграций и обязательно сохраните резервную копию.

## Личный режим

Для уже подготовленной локальной установки из папки API and biznes запускайте `./scripts/Start-Private.ps1` в PowerShell 7.4+. Проект Docker называется sausageshopprivate. Профиль compose.private.yaml отключает группу на обоих сервисах, включает Long Polling и отправку уведомлений. Токен хранится в max-token в отдельной защищённой папке SausageShopPrivate в профиле пользователя Windows. Для подключения MAX используется max-ca.pem только внутри контейнера. Другой обработчик обновлений для этого токена не запускайте.

В MAX откройте бота и нажмите «Начать». Доступны команды /start, /catalog и /orders. Написать может любой пользователь, нашедший бота. Для работы нужны запущенные Docker Desktop и компьютер с интернетом. Скрипт перезапуска не открывает сборы повторно. Чтобы временно остановить только приём сообщений на этой машине, выполните `docker stop sausageshopprivate-sausage-maxbot-1`. Для продолжения выполните `docker start sausageshopprivate-sausage-maxbot-1`. Не удаляйте тома Docker.
