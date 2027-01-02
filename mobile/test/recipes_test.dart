import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/calculator.dart';
import 'package:masterskaya/demo.dart';
import 'package:masterskaya/main.dart';
import 'package:masterskaya/production.dart';
import 'package:masterskaya/recipes.dart';

Future<void> page(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(340, 680);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await t.pumpAndSettle();
}

Future<void> click(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Из общего списка открывается рецепт выбранного товара', (
    t,
  ) async {
    final api = DemoApi();
    await page(t, Recipes(api));
    expect(find.text('Добавить товар'), findsOneWidget);
    expect(find.text('Все рецепты'), findsNothing);
    expect(find.text('Изменить товар'), findsNothing);
    expect(find.text('В архив'), findsNothing);
    await click(t, find.widgetWithText(ListTile, 'Ветчина'));
    expect(find.text('Добавить ингредиент'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Ветчина'), findsOneWidget);
  });
  testWidgets('Отмена сохраняет рецепт, подтверждение удаляет его из списка', (
    t,
  ) async {
    final api = DemoApi();
    final created = await api.post('recipes', {
      ...api.recipes.first,
      'name': 'Пробный рецепт',
    });
    await page(t, Recipes(api));
    await click(t, find.text('Пробный рецепт'));
    await click(t, find.byTooltip('Удалить рецепт'));
    await click(t, find.text('Назад'));
    expect(api.recipes.any((r) => r['id'] == created['id']), isTrue);

    await click(t, find.byTooltip('Удалить рецепт'));
    await click(t, find.widgetWithText(FilledButton, 'Удалить'));
    expect(api.recipes.any((r) => r['id'] == created['id']), isFalse);
    expect(find.text('Пробный рецепт'), findsNothing);
    expect(api.pools.first['products'][0]['recipeId'], 1);
  });

  testWidgets('Рецепт, используемый в сборе, защищён от удаления', (t) async {
    final api = DemoApi();
    await page(t, Recipes(api));
    await click(t, find.widgetWithText(ListTile, 'Сервелат'));
    await click(t, find.byTooltip('Удалить рецепт'));
    await click(t, find.widgetWithText(FilledButton, 'Удалить'));
    expect(find.textContaining('Рецепт используется в сборе'), findsOneWidget);
    expect(api.recipes.any((r) => r['id'] == 1), isTrue);
  });

  testWidgets('В заказах можно очистить данные и отдельно удалить сбор', (
    t,
  ) async {
    final api = DemoApi();
    final pool = api.pools.single;
    pool['status'] = 'Closed';
    api.orders.first['status'] = 'Draft';
    api.bought['1/1'] = true;
    await page(t, Workshop(initial: api));
    await click(t, find.widgetWithText(NavigationDestination, 'Заказы'));
    expect(find.text('Черновик'), findsNothing);
    await click(t, find.byTooltip('Управление сбором'));
    await click(t, find.text('Очистить данные сбора'));
    await click(t, find.widgetWithText(FilledButton, 'Очистить данные'));
    expect(api.pools, [pool]);
    expect(api.orders, isEmpty);
    expect(api.bought, isEmpty);

    await click(t, find.byTooltip('Управление сбором'));
    await click(t, find.text('Удалить сбор'));
    await click(t, find.widgetWithText(FilledButton, 'Удалить сбор'));
    expect(api.pools, isEmpty);
    expect(api.products, isNotEmpty);
    expect(api.recipes, isNotEmpty);
  });

  testWidgets('В пустом каталоге владелец создаёт первый товар', (t) async {
    final api = DemoApi(examples: false);
    await page(t, Recipes(api));
    expect(find.text('Нет активных товаров.'), findsOneWidget);
    await click(t, find.text('Добавить товар'));
    await t.enterText(find.byKey(const ValueKey('name')), 'Моя колбаса');
    await t.enterText(find.byKey(const ValueKey('pricePerPiece')), '320,50');
    await t.enterText(
      find.byKey(const ValueKey('estimatedUnitWeightGrams')),
      '480',
    );
    await click(t, find.text('Сохранить товар'));
    expect(api.products.single['pricePerPiece'], 320.5);
    expect(api.products.single['estimatedUnitWeightGrams'], 480);
    expect(api.recipes, isEmpty);
    expect(find.text('Создать рецепт'), findsOneWidget);
    await click(t, find.byTooltip('Действия с товаром'));
    await click(t, find.text('Удалить товар'));
    await click(t, find.widgetWithText(FilledButton, 'Удалить товар'));
    expect(api.products.single['isActive'], isFalse);
    expect(find.text('Моя колбаса'), findsNothing);
  });

  test('opening a draft snapshots the current active recipe', () async {
    final api = DemoApi();
    api.pools.first['status'] = 'Closed';
    final draft = await api.post('order-pools', {
      'name': 'Snapshot regression',
      'products': [
        {'productId': 1},
      ],
    });
    expect(draft['products'][0]['recipeId'], 1);
    await api.post('recipes', {...api.recipes.first, 'yieldGrams': 1000});
    final opened = await api.post('order-pools/${draft['id']}/open');
    expect(opened['products'][0]['recipeId'], api.recipes.last['id']);
    expect(api.pools.last['products'][0]['recipeId'], 1);
  });

  for (final (id, meat, spice) in [
    (1, '1 кг', '3 г'),
    (2, '1,2 кг', '4,8 г'),
    (3, '1,36 кг', '2,04 г'),
  ]) {
    testWidgets('Предварительная раскладка $id на две штуки', (t) async {
      final api = DemoApi();
      api.products.removeWhere((p) => p['id'] != id);
      api.recipes[id - 1]['isActive'] = false;
      final before = api.orders.toString();
      await page(t, Calculator(api));
      expect(find.textContaining('Предварительная'), findsWidgets);
      await click(t, find.byTooltip('Добавить штуку'));
      expect(find.text(meat), findsWidgets);
      expect(find.text(spice), findsWidgets);
      if (id == 3) expect(find.text('1,2 кг'), findsOneWidget);
      expect(api.orders.toString(), before);
    });
  }
  testWidgets('Расчёт требует веса и рецепта', (t) async {
    final api = DemoApi();
    api.products.first['estimatedUnitWeightGrams'] = null;
    api.recipes.clear();
    await page(t, Calculator(api));
    expect(find.textContaining('Не указан вес'), findsOneWidget);
    expect(find.textContaining('Нет рецепта'), findsOneWidget);
    expect(find.text('Ингредиенты'), findsNothing);
  });
  testWidgets('Проверенная версия сохраняется отдельно', (t) async {
    final api = DemoApi();
    final original = api.recipes.first.toString();
    await page(t, Recipes(api));
    await click(t, find.widgetWithText(ListTile, 'Сервелат'));
    final outputField = find.widgetWithText(
      TextFormField,
      'Выход готового продукта, кг',
    );
    expect(t.widget<TextFormField>(outputField).initialValue, '0,5');
    await t.ensureVisible(outputField);
    await t.enterText(outputField, '0,5025');
    await t.pumpAndSettle();
    await click(t, find.text('Сохранить новую версию'));
    expect(api.recipes.last['version'], 2);
    expect(api.recipes.last['yieldGrams'], 502.5);
    expect({...api.recipes.first, 'isActive': true}.toString(), original);
    expect(api.pools.first['products'][0]['recipeId'], 1);
  });
  testWidgets('До закрытия сообщаются последствия для корзин', (t) async {
    final api = DemoApi();
    await page(t, Production(api, api.pools.first, () {}, (_) {}));
    await click(t, find.text('Закрыть сбор'));
    expect(find.textContaining('корзин'), findsOneWidget);
    expect(api.pools.first['status'], 'Open');
  });
  testWidgets('Расчёт автоматически использует действующий рецепт', (t) async {
    final api = DemoApi();
    await api.post('recipes', {
      ...api.recipes.first,
      'yieldGrams': 1000,
      'notes': null,
    });
    await page(t, Calculator(api));
    expect(find.text('0,25 кг'), findsOneWidget);
    expect(find.textContaining('Версия'), findsNothing);
    await t.enterText(find.byType(TextField), '3');
    await t.pumpAndSettle();
    expect(find.text('1,5 кг'), findsOneWidget);
    expect(find.text('0,75 кг'), findsOneWidget);
  });
  testWidgets('Отметки сохраняются для закрытого сбора', (t) async {
    final api = DemoApi();
    api.pools.first['status'] = 'Closed';
    await page(t, Production(api, api.pools.first, () {}, (_) {}));
    expect(find.byType(CheckboxListTile), findsNothing);
    await click(t, find.text('Сырьё'));
    await click(t, find.byType(CheckboxListTile).first);
    expect(find.textContaining('Куплено'), findsOneWidget);
    final needs = await api.get('order-pools/1/shopping-list') as List;
    expect(needs.first['purchased'], true);
  });
}
