# Параметры

При наличии файлов в /run/secrets они имеют приоритет над переменными окружения. Файл .env.example служит памяткой. В Docker параметры указывают в окружении Compose до запуска. Настройки процесса читаются при старте.

| Compose или файл SHOP_HOME | Процесс Python | Значение |
|---|---|---|
| BOT_MODE | BOT_MODE | mock, polling или webhook |
| MAX_GROUP_ID | MAX_ALLOWED_CHAT_ID | Пустое значение отключает группы. Для подключения укажите отрицательный ID группы |
| max-token | MAX_BOT_TOKEN | Пустой файл в mock, токен MAX в остальных режимах |
| webhook | MAX_WEBHOOK_SECRET | Латинские буквы, цифры и дефис, 32–256 знаков |
| bot | BACKEND_BOT_KEY | Отдельный ключ внутренних запросов |
| callback | CALLBACK_SECRET | Отдельный ключ подписи кнопок |
| OUTBOX_ENABLED | OUTBOX_ENABLED | По умолчанию false. Включите для отправки уведомлений |
| OUTBOX_POLL_INTERVAL | OUTBOX_POLL_INTERVAL | Пауза между пакетами от 0,5 до 60 секунд, обычно 3 |
| BUSINESS_ZONE | BUSINESS_TIMEZONE | По умолчанию Europe/Moscow |
| SHOP_CONTACTS | CONTACTS | Публичные контакты организатора |
| PIN_ANNOUNCEMENTS | PIN_ANNOUNCEMENTS | Закрепление при наличии прав, по умолчанию false |
| NOTIFY_PRODUCTION, NOTIFY_DELIVERED | Настройки сервера C# | Дополнительные личные сообщения |
| WEBHOOK_PORT | WEBHOOK_PORT | В Compose меняет порт хоста, в контейнере 8443 |
| tls.crt, tls.key | TLS_CERT, TLS_KEY | Сертификат и ключ локального HTTPS |

Ключи bot и callback должны содержать минимум 32 символа ASCII. Генератор создаёт независимые случайные значения. Не подставляйте рабочий ключ в тесты.

Отдельно в процессе можно задать BACKEND_BASE_URL, HTTP_TIMEOUT в секундах, MAX_CA_FILE и STATE_DIR. В Compose внутренний адрес http://sausage-api:8080, рабочий каталог опроса /state. MOCK_CAPTURE используется только тестовым сценарием в mock. Он сохраняет учебные ответы в tmpfs для нажатия кнопок во время проверки. Никогда не включайте его с персональными данными.
