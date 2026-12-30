# Резервные копии на VPS · пошаговый конспект

Памятка для уже работающего проекта `sausage-test`. Используем отдельный каталог. База, API и бот остаются в старом каталоге со своими настройками. При ошибке любой команды остановись на этом шаге.

## 1. Передать архив с Windows

В PowerShell подставь тот же адрес, по которому уже заходил по SSH. Проверь его в панели провайдера.

```powershell
$server = 'root@IP_СЕРВЕРА'
$file = 'D:\Codex\SausageShop-Ops-1.0.tar.gz'
Get-FileHash $file -Algorithm SHA256
scp $file "${server}:/opt/sausage-shop/"
ssh $server
```

`scp` копирует один файл. `ssh` открывает консоль Ubuntu. Если SSH сообщает о смене ключа сервера, сверяй отпечаток через панель хостинга до продолжения.

## 2. Сверить установку в Ubuntu

```bash
cd /opt/sausage-shop
sha256sum SausageShop-Ops-1.0.tar.gz
docker ps -a --format 'table {{.Names}}\t{{.Status}}'
docker network ls --format '{{.Name}}' | grep '^sausage-test_'
df -h /opt
```

Сравни все символы SHA-256 с Windows без учёта регистра. Ожидаются три работающих контейнера с именами `sausage-test-sausage-postgres-1`, `sausage-test-sausage-api-1`, `sausage-test-sausage-maxbot-1` и сети `sausage-test_db`, `sausage-test_monitor`. Если уже есть контейнер operations, сначала проверь его состояние и источник запуска, чтобы не заменить его случайно.

Распакуй в новый каталог. Флаг `--keep-old-files` защищает существующие файлы от перезаписи. При повторном входе в SSH достаточно перейти в папку и снова задать переменные.

```bash
tar --keep-old-files -xzf SausageShop-Ops-1.0.tar.gz
cd /opt/sausage-shop/shop-ops-1.0
export SHOP_HOME=/opt/sausage-secrets
export BACKUP_INTERVAL_SECONDS=3600
stat -c '%a %U %n' "$SHOP_HOME" "$SHOP_HOME"/{backup,recipient,tls.crt,backups,alerts}
openssl x509 -in "$SHOP_HOME/tls.crt" -noout -enddate
docker compose -p sausage-test -f compose.secure.yaml config --quiet
```

Проверяем права, срок локального сертификата и синтаксис Compose. Корневой каталог секретов должен принадлежать root и иметь права 700. Если нет нужных файлов или сертификат просрочен, сначала разберись с этим. Не запускай повторно prepare.py. Убедись, что ключ восстановления restore.agekey сохранён на отдельном защищённом носителе. Содержимое ключей и токенов никому не отправляй.

## 3. Собрать и проверить службу

```bash
docker compose -p sausage-test -f compose.secure.yaml build operations
sh scripts/Test-Operations.sh
```

Собирается только образ operations. Тест использует временные данные без сети. Строка об ошибочном интервале ожидаема в отрицательном тесте. В конце должна быть строка про успешную проверку TLS и код выхода 0.

```bash
OP_UID=$(docker run --rm --network none --pull never --entrypoint id shop-ops-local -u)
echo "$OP_UID"
```

Узнаём числовой ID пользователя контейнера. В тесте это 70. Если вывода нет или получен 0, остановись. Далее даём чтение трёх файлов и запись только в две папки. Приватный ключ восстановления в контейнер не передаётся.

```bash
[[ "$OP_UID" =~ ^[1-9][0-9]*$ ]] && setfacl -m "u:$OP_UID:r" "$SHOP_HOME"/{backup,recipient,tls.crt}
[[ "$OP_UID" =~ ^[1-9][0-9]*$ ]] && setfacl -m "u:$OP_UID:rwx" "$SHOP_HOME"/{backups,alerts}
```

## 4. Включить только резервирование

Используй именно эту команду. Имя проекта соединяет службу с существующими сетями. Флаг `--no-deps` оставляет работающие сервисы в покое. Этот пакет не содержит исходников всего магазина. Не запускай из него общий `up` или `down`.

```bash
docker compose -p sausage-test -f compose.secure.yaml up -d --no-deps --no-build --wait --wait-timeout 140 operations
docker compose -p sausage-test -f compose.secure.yaml logs --tail 10 operations
docker compose -p sausage-test -f compose.secure.yaml exec -T operations sh /opt/worker.sh check && echo OK
ls -lt "$SHOP_HOME/backups" | head
docker ps --format 'table {{.Names}}\t{{.Status}}'
```

Успех означает, что есть свежий файл `shop-….dump.age`, запись `Backup OK`, результат `OK` и служба healthy. Если ожидание закончилось ошибкой, проверь журнал. Остановить только новую службу можно командой `docker compose -p sausage-test -f compose.secure.yaml stop operations`.

Первая копия создаётся при старте, следующие примерно раз в час и при изменении числа закрытых сборов. Служба проверяет состояние примерно раз в минуту. Для копии вне расписания выполни в каталоге пакета с заданной SHOP_HOME

```bash
docker compose -p sausage-test -f compose.secure.yaml exec -T operations sh /opt/worker.sh backup
```

В `$SHOP_HOME/alerts/events.log` записываются изменения состояния. Файла может ещё не быть. Метка `backup` означает сбой создания копии, `maxbot` — сбой проверки бота, `pending_notifications` — задержку уведомлений, `low_disk` — меньше 1 ГиБ доступного места. Предупреждения `tls_expires_30d` и `tls_expires_7d` относятся к внутреннему сертификату. Следи за местом на диске. Старые копии автоматически не удаляются. Оповещение на телефон и автоматическая выгрузка за пределы сервера отдельно не настроены.

## 5. Сохранить копию вне VPS и проверить восстановление

На Windows открой второе окно PowerShell. Скрипту нужны Python 3.10+ и уже проверенный SSH-хост. Он забирает последнюю законченную копию в папку SausageShopArchives в профиле пользователя и сверяет SHA-256. Ключ расшифровки остаётся отдельно.

```powershell
$server = 'root@IP_СЕРВЕРА'
Set-Location 'D:\Codex\BOT-MAX\API and biznes'
python scripts/copy_backup.py $server
```

Проверку восстановления выполняй на чистом доверенном компьютере с локальным Docker для Linux, где при запуске Docker не поднимется прежний бот. Используй только собственные архивы. Команды для PowerShell из папки с распакованным пакетом или проекта API

```powershell
docker build -t shop-ops-local ops
$archive = Read-Host 'Полный путь к скачанному файлу .dump.age'
$key = Read-Host 'Путь к файлу restore.agekey на защищённом носителе'
python ops/verify_backup.py $archive $key
```

Утилита создаёт временную PostgreSQL без сети, восстанавливает данные и печатает только сводку. Сверь число заказов, последний номер, суммы, клиентов и рецепты. Для базы предусмотрено 512 МиБ временного пространства. Не удаляй старые копии до успешной проверки.

Это резервирование одной базы. Для полного переноса отдельно сохраняй настройки, секреты, ключи защиты приложения и тома keyring и botstate. Права ролей shop_api и shop_reader нужно восстановить штатной подготовкой базы на новом стенде. [Что сохраняет pg_dump](https://www.postgresql.org/docs/18/app-pgdump.html).
