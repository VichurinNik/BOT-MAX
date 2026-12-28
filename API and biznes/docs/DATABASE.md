# PostgreSQL
```mermaid
erDiagram
 Category ||--o{ Product : groups
 Product ||--o{ Recipe : versions
 Recipe ||--|{ Part : includes
 Ingredient ||--o{ Part : measures
 Product ||--o{ Offer : listed
 Recipe ||--o{ Offer : fixes
 Pool ||--|{ Offer : assortment
 Pool ||--o{ MaxCart : scopes
 Pool ||--o{ Order : contains
 Customer ||--o{ Order : places
 Order ||--|{ Line : contains
 Offer ||--o{ Line : priced
 Pool ||--o{ Need : shopping
 Ingredient ||--o{ Need : requires
```

Id таблиц Pool и Order служат номерами. Пропуски допустимы. Время операций хранится в UTC, даты производства и доставки без времени. Массы и цены представлены numeric. Aliases хранится массивом строк PostgreSQL. Recipe.Version уникален в рамках продукта. В сборе один Offer на товар. Частичный уникальный индекс исключает одновременное открытие двух сборов. У Customer уникальный необязательный MaxUserId.

Receipt запоминает ключ обработанного события, отправителя и сериализованный ответ. Notice содержит очередь с арендой. History хранит изменения заказов и статусов сборов. Пользователи хранятся в таблицах ASP.NET Core Identity. Удаление активных справочных записей заменено архивацией. Действующие связи бизнес-таблиц защищены от каскадного удаления.

Миграция OrderReview добавляет в Order допускающее null поле RejectionReason. Значения статусов 0–5 сохраняются. PendingReview получает 6, Rejected получает 7. Существующие заказы остаются в своих статусах.

Миграции находятся в Infrastructure/Migrations. Вторую копию модели и ручной SQL для создания схемы не поддерживаем.
