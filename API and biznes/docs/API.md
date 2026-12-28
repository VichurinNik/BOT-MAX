# HTTP API

Рабочий пример в PowerShell 7 при запущенном сервере. Используйте отдельную тестовую базу, если отправляете команды создания.

```powershell
$hostUrl = 'http://127.0.0.1:5187'
$api = "$hostUrl/api/v1"
$login = @{userName='owner'; password=(Read-Host 'Пароль' -MaskInput)} | ConvertTo-Json
$session = Invoke-RestMethod "$api/auth/login" -Method Post -Body $login -ContentType 'application/json'
$headers = @{Authorization="Bearer $($session.accessToken)"}
Invoke-RestMethod "$api/analytics/dashboard" -Headers $headers
Invoke-RestMethod "$hostUrl/openapi/v1.json" -Headers $headers -OutFile "$env:TEMP/shop-openapi.json"
```

## Ресурсы владельца

Префикс /api/v1. Числа передаются как JSON numbers, статусы и единицы как строки. Даты в формате ISO 8601. Ошибки возвращаются как ProblemDetails, например при попытке подтверждения вне сбора.

```json
{"status":409,"title":"Conflict","detail":"Приём заказов закрыт"}
```

Списки GET принимают page от 1, size от 1 до 100, sort=asc либо по умолчанию новые сверху. q ищет по имени в справочниках. Формат ответа {"total":0,"items":[]}. Заказы дополнительно принимают customerId, poolId и status.

| Ресурс | Операции |
|---|---|
| categories, products, ingredients, customers, recipes | GET списка и /{id}, POST, PUT /{id}, DELETE /{id} для архива |
| recipes/{id} | GET versions, POST calculate с {"grams":1000}, POST copy?targetProductId=2 |
| order-pools | GET списка, /current и /{id}, POST, PUT /{id} |
| order-pools/{id} | POST copy, open, close, purchasing, start-production, ready, complete, cancel |
| order-pools/{id} | GET orders, summary, production-plan, shopping-list |
| order-pools/{id}/shopping-list/{needId} | PUT ?purchased=true после закрытия |
| customers/{id}/orders | GET истории |
| orders | GET списка и /{id}, POST, PUT /{id} |
| orders/{id}/delivery | PUT расчёта доставки владельцем |
| orders/{id} | POST confirm, review, cancel, weigh, ready, deliver |
| analytics/{report} | GET dashboard, products, customers, sales, ingredients, order-pools |
| notifications/failed | GET недоставленных после исчерпания попыток |

Для отчётов используйте period=today, week, month или year, либо from и to в формате YYYY-MM-DD включительно. Уточнить сбор можно через poolId. Начало недели — понедельник. По умолчанию все даты.

## Решения владельца

Запрос `GET /api/v1/orders?poolId=4&status=PendingReview&sort=review` возвращает заявки выбранного сбора. Поле `total` учитывает фильтры до пагинации. Без фильтра по статусу `sort=review` ставит ожидающие заявки первыми, затем остальные заказы. Внутри каждой группы сверху новые.

Передайте в `POST /api/v1/orders/{id}/review` текущую метку `updatedAt` из карточки без округления. Для одобрения укажите `approve=true`. При отказе укажите причину для покупателя длиной до 200 символов.

```json
{"approve":false,"updatedAt":"2026-12-28T09:31:04.123456Z","reason":"Не осталось свободных мест в сборе"}
```

Сервер возвращает OrderView со статусом Confirmed или Rejected и полем rejectionReason. Пустая или слишком длинная причина отказа даёт 422. При устаревшей версии, повторном решении, закрытом сборе или нехватке лимита для одобрения сервер возвращает 409. Обновите карточку перед следующим действием. Маршрут confirm предназначен для ручных черновиков.

Владельцу для отмены через `POST /api/v1/orders/{id}/cancel` рекомендуется передавать параметр запроса `updatedAt` из карточки в кодировке URL. При несовпадении версии сервер вернёт 409. Заявку PendingReview владелец может только одобрить или отклонить через review. Отмена покупателем через MAX остаётся доступной до срока приёма.

## Пример производственного цикла

Отправляйте каждую строку по отдельности. Подставляйте возвращённые id вместо единиц. Для строки взвешивания нужен id из массива items заказа. Все нормы ниже условны и нужны для проверки расчётов.

```http
POST /api/v1/products
{"name":"Тестовый товар","pricePerKg":500,"estimatedUnitWeightGrams":250,"aliases":["тестового"]}

POST /api/v1/ingredients
{"name":"Компонент","unit":"G"}

POST /api/v1/recipes
{"productId":1,"name":"Тест","yieldGrams":10000,"items":[{"ingredientId":1,"quantity":6,"unit":"Kg"}]}

POST /api/v1/order-pools
{"name":"Первая партия","products":[{"productId":1,"limit":100}]}

POST /api/v1/order-pools/1/open

POST /api/v1/customers
{"displayName":"Покупатель"}

POST /api/v1/orders
{"customerId":1,"poolId":1,"items":[{"productId":1,"quantity":4}]}

POST /api/v1/orders/1/confirm
POST /api/v1/order-pools/1/close
GET /api/v1/order-pools/1/shopping-list
POST /api/v1/order-pools/1/start-production

POST /api/v1/orders/1/weigh
{"items":[{"itemId":1,"actualWeightGrams":1080}]}

POST /api/v1/orders/1/ready
POST /api/v1/order-pools/1/ready
POST /api/v1/orders/1/deliver
POST /api/v1/order-pools/1/complete
```

Результат — 600 г компонента, 500 ₽ ориентировочно и 540 ₽ после взвешивания. Для корректировки после закрытия до начала производства передайте reason в PUT заказа либо ?reason=... в POST отмены. При исправлении состава используйте полный список строк.

Единицы G, Kg, Ml, L, Cm, M, Piece. PUT справочника активирует обновляемую запись. Для рецепта POST и PUT сохраняют новую активную версию. Копирование рецепта делает его действующим у целевого товара.
Снимок контракта для разработки клиентов — [openapi.json](openapi.json). Обновляйте его после изменения маршрутов.

## Цены и доставка

В продукте передавайте ровно одно значение — pricePerKg или pricePerPiece. Например, для паштета передайте {"name":"Паштет печен.","pricePerPiece":140,"estimatedUnitWeightGrams":300}. При цене за кг доступен заказ по весу (canOrderByWeight). Для заказа штуками (canOrderPieces) укажите estimatedUnitWeightGrams до открытия сбора. Для поштучной цены и лимита в штуках этот вес обязателен.

Пример массива items для двух штук одного продукта и 1,5 кг другого

```json
[{"productId":1,"quantity":2},{"productId":2,"weightGrams":1500}]
```

Повторные строки одного товара суммируются. Если указаны оба поля, граммы добавляются к весу штук. estimatedWeightGrams отражает общий плановый вес. Для весового товара при взвешивании передайте фактический вес всей строки.

### Доставка

Владелец передаёт PUT /api/v1/orders/{id}/delivery до выдачи заказа. Пример с условным тарифом

```json
{"city":"Сызрань","distanceKm":4.5,"ratePerKm":20}
```

Вместо расчёта за км можно передать {"city":"Сызрань","fee":90}. Расстояние вводится вручную. Запрос полностью заменяет расчёт. При смене адреса расчёт сбрасывается.

quotedDeliveryFee хранит стоимость до льготы. В указанном в настройках городе (Сызрань) доставка бесплатна от 1 000 ₽ за товары включительно. Условие проверяется повторно после взвешивания. estimatedTotal и finalTotal относятся к товарам. deliveryFee отражает плату за доставку, amountDue включает её. До уточнения стоимости доставки оба поля могут быть null. Пока finalTotal не определён, сумма предварительная.
