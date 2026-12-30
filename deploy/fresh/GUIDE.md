# Мастерская • чистая установка на Play2Go

Эта инструкция создаёт новую базу в Ubuntu 26.04 LTS amd64. Восстанавливаются программы и настройки проекта, старые учётные записи, заказы и сеансы не переносятся. Иди по шагам. Если проверка не прошла, остановись на этом шаге. Команды с пометкой Windows вводятся в PowerShell компьютера. Ubuntu означает консоль хостинга или SSH после входа.

## 0. До очистки диска

Если VPS ещё существует, сначала проверь [статус Play2Go](https://status.play2go.cloud/). При аварии панели дождись восстановления или запроси у поддержки снимок диска. Переустановка не исправляет аварию сети хостинга. Обычная перезагрузка сохраняет диск, переустановка стирает его. Если доступ вернулся, сохрани последнюю копию и /opt/sausage-secrets/restore.agekey на отдельном защищённом носителе. Без исходного ключа старый архив .dump.age не расшифруется. Не отправляй ключи в чат. Если диск уже чистый, переходи дальше.

Для рабочих заказов предварительно проверь место хранения данных клиентов. Для испытания на немецком VPS используй только вымышленные данные. Не объявляй сбор. Пользователи смогут написать боту сразу после включения max.

## 1. Панель хостинга

Выбери свой VPS, проверь номер и диск. При осознанном решении начать с нуля выбери Ubuntu 26.04 LTS x86_64 (amd64), чистый образ без панели и Docker. Установщик рассчитан на свободную машину с SSH по порту 22. Сохрани новый пароль root в менеджере паролей. Дождись приглашения login в VNC. В панели проверь текущий IPv4, он мог измениться.

## 2. Подтвердить личность нового сервера

В консоли VNC войди под root. Введи

```bash
cat /etc/os-release
uname -m
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
systemctl is-active ssh.socket ssh.service
df -h /
```

Запомни отпечаток SHA256. Достаточно активного слушающего сокета или службы. При недоступности SSH снаружи сначала разберись с доступом через хостинг. Не переустанавливай повторно.

В Windows один раз в каждом новом окне установи переменные. Если IP сменился, подставь новый адрес из панели.

```powershell
$ip = '48.102.141.165'
$server = "root@$ip"
$file = 'D:\Codex\SausageShop-Fresh-1.0.tar.gz'
ssh -o ConnectTimeout=15 $server
```

При первом входе сравни отпечаток ED25519 с VNC. Если после подтверждённой переустановки появляется REMOTE HOST IDENTIFICATION HAS CHANGED, сначала сверь новый отпечаток с VNC и только при совпадении замени старую запись для этого IP в Windows

```powershell
ssh-keygen -R $ip
ssh -o HostKeyAlgorithms=ssh-ed25519 $server
```

При несовпадении не продолжай. Пароль при вводе не отображается. Оставь VNC открытой.

## 3. Домен и обновление Ubuntu

В [DuckDNS](https://www.duckdns.org/) у sosiska2603 укажи IPv4 VPS и нажми Update IP. Не указывай домашний адрес. Удали устаревшую AAAA-запись, если IPv6 на VPS не используется. В Windows проверь DNS

```powershell
Resolve-DnsName sosiska2603.duckdns.org -Type A
```

В Ubuntu проверь, что ответ содержит IP сервера. Установи обновления. Это может занять несколько минут.

```bash
getent ahostsv4 sosiska2603.duckdns.org
apt-get update && DEBIAN_FRONTEND=noninteractive apt-get -y upgrade
test ! -f /var/run/reboot-required || echo 'Reboot required'
```

Если требуется перезагрузка, выполни reboot, дождись загрузки и проверь повторный вход по SSH ещё до установки магазина. Если доступ снова пропал на чистой ОС, обратись к хостингу.

## 4. Передать один файл

В Windows с переменными из шага 2

```powershell
Get-FileHash $file -Algorithm SHA256
scp $file "${server}:/opt/"
ssh $server
```

В Ubuntu

```bash
cd /opt
sha256sum SausageShop-Fresh-1.0.tar.gz
```

Сравни все 64 символа с Windows без учёта регистра. Только при совпадении распакуй один раз

```bash
tar --keep-old-files -xzf SausageShop-Fresh-1.0.tar.gz
cd /opt/shop-fresh-1.0
sha256sum -c SHA256SUMS --quiet
echo $?
```

Ожидается 0. При повторном подключении достаточно cd /opt/shop-fresh-1.0.

## 5. Поставить базовую систему

Запускай через SSH с порта 22. В панели провайдера при наличии отдельного фильтра разреши входящие TCP 22, 80 и 443. Не открывай 5432, 8080, 8443 и 9443.

```bash
cd /opt/shop-fresh-1.0
bash install.sh base
```

Скрипт проверяет чистоту сервера, ставит Docker Engine с Compose, Caddy, Fail2Ban, UFW и ежедневные обновления Ubuntu. Если swap отсутствует, создаёт 2 ГиБ. По очереди собирает контейнеры, создаёт секреты в /opt/sausage-secrets, базу PostgreSQL 18 и роли, выполняет миграции, запускает .NET API, MAX в mock и operations. Подключает HTTPS и таймер внутреннего TLS. Локальный часовой пояс приложения Europe/Samara. Сборка зависит от доступности Docker Hub, NuGet, PyPI, репозиториев Ubuntu, Docker, Caddy и Microsoft.

Дождись BASE OK. HTTPS 401. MAX still in mock mode. Если команда завершилась ошибкой, не запускай установку поверх другого магазина и не удаляй тома. Исправь причину, затем повтори base в той же папке. Если написано Missing, проверь неполную инициализацию отдельно. После успешного base повторный запуск блокируется.

## 6. Проверить новую базу и доступ

Ubuntu

```bash
docker ps --format 'table {{.Names}}\t{{.Status}}'
ufw status verbose
fail2ban-client status sshd
docker exec sausage-test-sausage-postgres-1 psql -U shop -d sausage -c 'SELECT (SELECT count(*) FROM "Product") AS products,(SELECT count(*) FROM "Recipe") AS recipes,(SELECT count(*) FROM "Order") AS orders;'
ls -lht /opt/sausage-secrets/backups
```

На новой базе с обновлённым compose ожидаются четыре healthy, пустой каталог, ноль заказов и первая копия. Владелец создаёт товары и рецепты в приложении.

Во втором окне Windows проверь HTTPS извне и повторный вход SSH, не закрывая первое окно.

```powershell
curl.exe -i --connect-timeout 15 https://sosiska2603.duckdns.org/api/v1/order-pools/current
```

HTTP 401 ожидаем без авторизации. Если сертификат не выдан, проверь DNS и journalctl -u caddy -n 30 --no-pager. Не отключай проверку сертификата.

## 7. Сохранить доступы

На личном экране вне записи и демонстрации в SSH по очереди просмотри два файла. Вывод секретный, не присылай его или скриншоты.

```bash
cat /opt/sausage-secrets/owner && echo
cat /opt/sausage-secrets/totp && echo
```

Первое значение сохрани в менеджере паролей. Второе добавь в аутентификатор как новый ключ по времени, Base32, SHA-1, 6 цифр, 30 секунд. Для входа в «Мастерскую» выйди из старой сессии. Адрес https://sosiska2603.duckdns.org без пути, логин owner, новый пароль и текущий код. Пароль root нужен только для SSH.

Сохрани новый ключ восстановления отдельно от базы. Пример Windows для подключённого защищённого носителя E с новой папкой. Если буква другая, замени её. Не перезаписывай старый ключ.

```powershell
$folder = New-Item -ItemType Directory -Path ("E:\ShopKeys-" + (Get-Date -Format yyyyMMdd-HHmmss)) -ErrorAction Stop
scp "${server}:/opt/sausage-secrets/restore.agekey" "$($folder.FullName)\restore.agekey"
python 'D:\Codex\BOT-MAX\API and biznes\scripts\copy_backup.py' $server
```

Дополнительно сохрани в защищённом хранилище секреты, ключи Data Protection, том keyring и состояние botstate для полного переноса. Копия PostgreSQL сама по себе не содержит всё окружение. Инструкции по проверке восстановления находятся в API and biznes/docs/VPS_BACKUPS.md. До проверки восстановления старые архивы не удаляй.

## 8. Подключить MAX для личных сообщений

Убедись, что прежний VPS и домашний бот больше не получают события. Получи новый токен того же бота в кабинете MAX, так как прежний был в переписке. Не присылай его. Если проверяешь только инфраструктуру, можешь остановиться после base.

В SSH

```bash
cd /opt/shop-fresh-1.0
bash install.sh max
```

Вставь токен только при приглашении New MAX token и нажми Enter. Ввод скрыт. Скрипт проверит MAX ID 675478520 и Webhooks 0, затем включит Long Polling, уведомления и диагностику. Если проверка не проходит, не удаляй подписки вслепую. Для исправления неверного токена до запуска используй nano /opt/sausage-secrets/max-token на личном экране и проверь ACL для UID 65534. Затем повтори max.

Проверка в Ubuntu

```bash
docker exec sausage-test-sausage-maxbot-1 printenv BOT_MODE OUTBOX_ENABLED
systemctl list-timers --all | grep shop
python3 -I -B /opt/sausage-shop/shop-maintenance-1.0/check.py sosiska2603.duckdns.org
python3 -I -B /opt/sausage-shop/shop-tls-1.0/renew.py
```

Ждём polling, true, два таймера, OK по всем проверкам и DRY RUN OK. В MAX отправь /start и /catalog. При закрытом сборе бот сообщает, что приём закрыт. При необходимости остановить приём можно командой docker stop sausage-test-sausage-maxbot-1. Не запускай общий docker compose up без рабочих файлов конфигурации, иначе вернётся mock.

## 9. Проверить автозапуск

Сначала проверь VNC и вход по SSH во втором окне. Когда допустим короткий перерыв, выполни в Ubuntu

```bash
docker exec sausage-test-operations-1 sh /opt/worker.sh backup
ls -lht /opt/sausage-secrets/backups
```

Только после Backup OK и сохранения копий выполни reboot. Через 1–3 минуты подключись повторно. Не запускай контейнеры вручную.

```bash
uptime
systemctl --failed
docker ps
systemctl list-timers --all | grep shop
python3 -I -B /opt/sausage-shop/shop-maintenance-1.0/check.py sosiska2603.duckdns.org
```

При ошибке SSH зайди в VNC, выполни systemctl status ssh.socket ssh.service --no-pager и journalctl -b -u ssh -n 20 --no-pager. Если нет доступа и к панели, обратись в поддержку без повторного стирания диска.

Через 65–70 минут непрерывной работы проверь docker logs --tail 10 sausage-test-operations-1 и ls -lht /opt/sausage-secrets/backups. Должна появиться новая копия по расписанию. Контрольный заказ выполняй отдельно, только после проверки рецептур и места хранения данных. Убедись, что заказ до одобрения отсутствует в закупках, после одобрения учитывается один раз, а итоговую цену получает только его покупатель.

## Источники и границы

[Docker Engine для Ubuntu](https://docs.docker.com/engine/install/ubuntu/) · [Docker Compose up](https://docs.docker.com/reference/cli/docker/compose/up/) · [Caddy](https://caddyserver.com/docs/install) · [MAX](https://dev.max.ru/docs-api/methods/GET/me).

Пакет фиксирует локальные исходники проекта, версии системных пакетов и базовых Docker-образов зависят от даты установки. Автоудаление архивов, удалённое резервирование и внешние оповещения не включены. Не присылай пароли, ключи, токены и неотредактированные журналы с личными данными.
