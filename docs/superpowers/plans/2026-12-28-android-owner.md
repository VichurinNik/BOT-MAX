# Android Owner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Выдать владельцу подписанный APK с одобрением заказов и расчётом производства, работающий с API магазина.

**Architecture:** Правила и записи остаются на сервере C#. MAX показывает покупателю статус. Приложение использует API владельца и отдельный демонстрационный режим без реальных данных.

**Tech Stack:** .NET 10, PostgreSQL 18, Python 3.13, Flutter, Android.

**Spec:** [Согласованное описание](../specs/2026-12-28-android-owner-design.md). Только пункты 1–4. Без аренды, переноса и изменения работающего магазина.

**Review Focus:** Не учитывать ожидающие заявки в плане и суммах. Не терять изменения при одновременных решениях. Не блокировать разбор заявок после дедлайна. Не смешивать выход и сырьё. Не направлять ключи и реальные заявки в деморежим.

### 1. Сервер и MAX
**Files:** API and biznes/{Domain/Rules.cs,Application/{Orders,Production,Analytics,Max,Cart,Contacts,Pools}.cs,Routes.cs,tests/ApiTests.cs,ops/check.py}, SausageShop.MaxBot/{src/sausage_bot/{dialog,views}.py,tests/test_dialog.py}.
**Interfaces:** Добавить PendingReview и Rejected с сохранением старых значений. POST /api/v1/orders/{id}/review с полями approve, updatedAt, reason возвращает OrderView. История и уведомления MAX отражают решение.
- [ ] Сначала воспроизвести в тестах отсутствие стадии рассмотрения. Покрыть изменение и отмену, устаревшее решение, лимит, дедлайн и закрытие.
- [ ] Реализовать переходы, закупки и статистику, сохранить прежние ручные и принятые заказы.
- [ ] Обновить сообщения MAX, документацию контракта и стенд.
- [ ] Проверить Test-Postgres.ps1 и pytest. Сохранить изменения в Git.

### 2. Android и доступ к данным
**Files:** mobile/pubspec.yaml, mobile/android/, mobile/lib/{main,api,demo}.dart, mobile/test/api_test.dart.
**Interfaces:** Единый клиент с get, post, put под /api/v1. Вход owner с TOTP, refresh и logout, HTTPS, Android Keystore. Демо на отдельных данных.
- [ ] Подготовить Flutter и Android SDK. Добавить тесты адреса, ошибок, истечения сеанса и изоляции демо.
- [ ] Подключить защищённую авторизацию и хранение сеанса. Не повторять изменяющий запрос после сетевой неопределённости.
- [ ] Проверить flutter test, сохранить код клиента.

### 3. Рабочие экраны
**Files:** mobile/lib/{home,orders,calculator,production,recipes}.dart, mobile/test/widget_test.dart.
**Interfaces:** Клиент шага 2, review шага 1, текущие API /orders, /recipes, /order-pools, /analytics.
- [ ] Задать тесты принятия и отказа, пустого списка, сбоев и расчёта трёх рецептов, включая 1,36 кг мяса для двух рубленых.
- [ ] Реализовать главную и статистику, фильтры и страницы заказов, решение, доставку и вес.
- [ ] Добавить отдельный калькулятор, редактор рецептов, этапы сборов и закупки.
- [ ] Проверить flutter analyze и flutter test, сохранить экраны.

### 4. Проверка и APK
**Files:** mobile/android/app/build.gradle.kts, mobile/README.md, README.md. Ключ и готовый APK вне Git.
- [ ] Проверить Test-Secure.ps1 с тестовым MAX и PostgreSQL. Проверить приложение на эмуляторе, если доступен, включая связь с тестовым API.
- [ ] Собрать flutter build apk --release с локальной подписью и проверить apksigner, SHA-256.
- [ ] Записать порядок установки, требования к будущему HTTPS-адресу и границы проверки. Передать APK и сохранить документацию.

