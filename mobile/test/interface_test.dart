import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/demo.dart';
import 'package:masterskaya/main.dart';

void main() {
  testWidgets('Копирование контактов оставляет решение доступным', (t) async {
    final api = DemoApi();
    final messenger = t.binding.defaultBinaryMessenger;
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await t.pumpWidget(Workshop(initial: api));
    await t.pumpAndSettle();
    await t.tap(find.text('Заказы').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Анна Примерова').first);
    await t.pumpAndSettle();
    expect(copied, isEmpty);
    for (final name in ['телефон', 'адрес']) {
      final button = find.byTooltip('Скопировать $name');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('Отклонить').hitTestable(), findsOneWidget);
    }
    expect(copied, [
      api.orders.first['recipientPhone'],
      api.orders.first['deliveryAddress'],
    ]);
    await t.pump(const Duration(seconds: 3));
    expect(find.byTooltip('Скопировано'), findsNothing);
  });
  testWidgets('Доли товаров используют вес из отчёта API', (t) async {
    final demo = DemoApi(now: () => DateTime.utc(2026, 12, 16, 12));
    await t.pumpWidget(Workshop(initial: demo));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Статистика за период'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Рубленая'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1,8 кг'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      closeTo(.25, .0001),
    );
  });
  testWidgets('Длинный заказ сохраняет кнопки при прокрутке', (t) async {
    t.view.physicalSize = const Size(320, 680);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final api = DemoApi();
    final o = api.orders.first;
    o['items'] = List.filled(10, o['items'][0]);
    o['estimatedTotal'] = 6400;
    await t.pumpWidget(Workshop(initial: api));
    await t.pumpAndSettle();
    await t.tap(find.text('Заказы').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Анна Примерова').first);
    await t.pumpAndSettle();
    final button = find.text('Принять в работу');
    final before = t.getCenter(button);
    await t.drag(find.byType(ListView).last, const Offset(0, -450));
    await t.pumpAndSettle();
    expect(t.getCenter(button), before);
    expect(button.hitTestable(), findsOneWidget);
    expect(find.text('Отклонить').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Пустой магазин ведёт к созданию сбора', (t) async {
    final demo = DemoApi()..pools.clear();
    await t.pumpWidget(Workshop(initial: demo));
    await t.pumpAndSettle();
    await t.tap(find.text('Перейти к созданию сбора'));
    await t.pumpAndSettle();
    expect(find.text('Новый сбор'), findsOneWidget);
  });
  testWidgets('Быстрый расчёт на десять штук не меняет заказы', (t) async {
    final demo = DemoApi();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final before = demo.orders.toString();
    await t.pumpWidget(Workshop(initial: demo));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Калькулятор'), 140);
    await t.tap(find.text('Калькулятор'));
    await t.pumpAndSettle();
    await t.tap(find.text('10'));
    await t.pumpAndSettle();
    expect(find.text('5 кг'), findsNWidgets(2));
    expect(demo.orders.toString(), before);
  });
  testWidgets(
    'Поиск по телефону в заявках сохраняет статус и открывает заказ',
    (t) async {
      final api = DemoApi();
      await t.pumpWidget(Workshop(initial: api));
      await t.pumpAndSettle();
      await t.tap(find.text('На рассмотрении'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Найти заказ'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Мария');
      await t.pumpAndSettle();
      expect(find.text('Заказы не найдены'), findsOneWidget);
      await t.enterText(find.byType(TextField), '000-00-01');
      await t.pumpAndSettle();
      await t.tap(find.text('Павел Примеров').last);
      await t.pumpAndSettle();
      expect(find.text('Заказ №104'), findsOneWidget);
    },
  );
  testWidgets('Узкий экран и увеличенный текст', (t) async {
    t.view.physicalSize = const Size(320, 680);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(Workshop(initial: DemoApi()));
    await t.pumpAndSettle();
    for (final name in ['Заказы', 'Расчёт', 'Партия', 'Рецепты', 'Главная']) {
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });
}
