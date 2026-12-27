# Архитектура

```mermaid
flowchart LR
  MAX --> Python[SausageShop.MaxBot]
  Python -->|X-Bot-Key| API
  Owner[Клиент владельца] -->|Bearer| API
  API --> Application
  Application --> Domain
  Application --> IStore
  Infrastructure -. реализует .-> IStore
  Infrastructure --> PostgreSQL
```

Исходный проект Visual Studio содержит точку входа, фильтры транзакций, вход и маршруты Minimal API. Contracts определяет входные и выходные модели. Application реализует сценарии через ShopService, разделённый по предметным областям. Domain содержит сущности и чистые расчёты. Infrastructure предоставляет ShopDb, миграции и хранилище Identity. Запросы Application используют EF Core через IStore.

Изменения заказов, каталогов и уведомлений проходят в транзакции с общей блокировкой PostgreSQL pg_advisory_xact_lock. Это осознанное ограничение параллелизма для одного небольшого цеха. Чтение доступно параллельно. При росте нагрузки сначала измерьте время ожидания. Внешних сетевых вызовов внутри транзакции нет.

Владелец и бот не имеют прямого доступа к PostgreSQL. Доступ бота ограничен внутренней группой маршрутов. Сведения о клиентах, исходные сообщения, секреты и тела запросов не следует включать в логи.
