# SausageShop Implementation Plan
**Goal** — API производства под заказ с независимым клиентом MAX.
**Architecture** — Domain → Application, EF Core в Infrastructure, Web API в исходном проекте.
**Tech Stack** — .NET 10, PostgreSQL, xUnit.
**Spec** — ../../docs/superpowers/specs/2026-12-27-sausageshop-design.md и согласованный план в чате.
## Global Constraints
Один открытый сбор, цены за кг, целые палки, оплата при доставке вне приложения. Секреты только из окружения.
## Review Focus
Дубли кнопок, гонка закрытия, чужой заказ, смена рецепта, округление на границе копейки.
## Задачи
Для каждой задачи сначала добавить тест, проверить падение через dotnet test, реализовать и повторить тест.
- [x] Domain/Rules.cs и tests/RulesTests.cs. Price(1080,500) = 540, несовместимые единицы отклоняются. Переходы только по графу.
- [x] Infrastructure/ShopDb.cs и Program.cs. Миграция пустой БД, запрет анонимного доступа, вход владельца без регистрации. Проверка через tests/ApiTests.cs.
- [x] Application/Catalog.cs и Pools.cs. Зафиксировать версию при открытии, исключить второй открытый сбор. Проверить создание новой версии после открытия.
- [x] Application/Orders.cs и Production.cs. Проверить подтверждение, отмену, лимит и закрытие в транзакции. 4 × 250 г → 1 кг, после взвешивания 1080 г.
- [x] Application/Max.cs и Parser.cs. Проверить чужие кнопки и повтор события. Сохранять результат и уведомление атомарно.
- [x] Analytics.cs, документация и Docker. Проверить сумму доставленных, OpenAPI, dotnet test -c Release и docker compose config.

