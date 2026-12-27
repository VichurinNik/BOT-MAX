# Воспроизведение проверок

В каталоге бота после [установки](INSTALLATION.md)

```powershell
.venv/Scripts/ruff check .
.venv/Scripts/ruff format --check .
.venv/Scripts/mypy src
.venv/Scripts/python -m pytest
.venv/Scripts/python -m pytest --cov=sausage_bot
.venv/Scripts/python -m pip_audit -r requirements.lock --no-deps --disable-pip
```

При изменении зависимостей обновите uv.lock и выполните `uv export --frozen --no-dev --no-emit-project -o requirements.lock`. Docker устанавливает зависимости с проверкой хешей.

В PowerShell 7.4+ из каталога API and biznes

```powershell
dotnet build 'API and biznes.slnx' -c Release
./scripts/Test-Postgres.ps1
$env:SHOP_SOAK_SECONDS='60'
./scripts/Test-Secure.ps1
Remove-Item Env:SHOP_SOAK_SECONDS
```

Test-Postgres запускает dotnet test с временной БД. Test-Secure использует отдельный случайный проект Compose и порты 19443 и 18443. Скрипт создаёт секреты, запускает HTTPS и MFA, отправляет учебные события, извлекает реально сформированные кнопки из временного файла в контейнере и подтверждает заказ. Проверяется защита от чужого пользователя, повторной доставки, неверного секрета и превышения размера. Далее выполняются взвешивание, выдача, восстановление копии, перезапуск, оформление двух товаров, параллельные покупки и проверка журналов. SHOP_SOAK_SECONDS добавляет циклы проверки меню и готовности с секундной паузой.

Для реального приёмочного испытания используйте отдельную группу, тестовый аккаунт и токен. Проверьте показ фото, права группы, глубокую ссылку, нажатие кнопок и личную доставку при недоступном адресате. Под контролем владельца сравните итог взвешивания и доставки с ручным расчётом. Нагрузочный тест на MAX не выполняйте.
