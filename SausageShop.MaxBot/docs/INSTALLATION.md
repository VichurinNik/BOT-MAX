# Установка для разработки

Проект рассчитан на Python 3.13. В каталоге SausageShop.MaxBot выполните

```powershell
python -m venv .venv
.venv/Scripts/python -m pip install uv
.venv/Scripts/uv sync --frozen --inexact
.venv/Scripts/python -m pytest -q
```

Для запуска без Docker заранее подготовьте отдельный тестовый сервер C# и ключ бота. Передайте переменные из [.env.example](../.env.example) через окружение процесса. BACKEND_BASE_URL должен быть корнем доступного внутреннего API. Не направляйте его на HTTPS-порт владельца. Секреты передавайте из защищённого хранилища. Запуск из папки проекта

```powershell
$env:PYTHONPATH='src'
.venv/Scripts/python -m sausage_bot.main
```

При локальных настройках без TLS используйте только 127.0.0.1. Для проверки всех компонентов проще выполнить [тест изолированной установки](TESTING.md). Для работы с реальными клиентами используйте [защищённый профиль](DEPLOYMENT.md).
