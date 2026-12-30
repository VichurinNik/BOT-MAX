# Проверка сервера магазина

В Ubuntu перейди в /opt/sausage-shop/shop-maintenance-1.0. Сначала выполни один ручной запуск. Вместо shop.example укажи домен магазина без https://.

```bash
python3 -I -B check.py shop.example
echo $?
```

Код 0 означает, что текущие проверки прошли. При коде 1 смотри строки CHECK. Сценарий обращается к локальному Docker и портам 443, 9443 и 8443 через 127.0.0.1. Он проверяет имя и срок сертификата, закрытый маршрут API без входа (ожидается 401), режим MAX и состояние четырёх контейнеров. Публичный DNS и доступ из интернета проверяются отдельно.

Для копий проверяются время изменения, имя, минимальный размер и заголовок age. Это не проверка расшифровки. Порог давности 70 минут, места на диске 1 ГиБ, сертификата 30 дней. Прогноз хранения оставляет все копии за 48 часов, далее одну в сутки до 30 дней, затем одну за календарный месяц до 183 дней. Ни один файл не удаляется. Сертификаты автоматически этим скриптом не обновляются.

## Необязательный почасовой запуск после ручной проверки

Убедись, что путь установки принадлежит root и недоступен другим пользователям на запись. Подставь реальный домен. Эти команды рассчитаны на первую установку.

```bash
printf '%s\n' 'SHOP_DOMAIN=shop.example' > /etc/sausage-shop-check.conf
install -m 0644 shop-check.service shop-check.timer /etc/systemd/system/
systemctl daemon-reload
systemd-analyze verify /etc/systemd/system/shop-check.service /etc/systemd/system/shop-check.timer
```

Если ошибок нет, запусти разовую проверку и проверь журнал.

```bash
systemctl start shop-check.service
journalctl -u shop-check.service -n 25 --no-pager
```

После успешной проверки включи расписание.

```bash
systemctl enable --now shop-check.timer
systemctl list-timers shop-check.timer
```

Остановить расписание можно командой `systemctl disable --now shop-check.timer`. Результаты остаются на VPS в журнале systemd. Уведомления на телефон не отправляются.
