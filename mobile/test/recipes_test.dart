import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/calculator.dart';
import 'package:masterskaya/demo.dart';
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
    await click(t, find.text('Все рецепты'));
    await click(t, find.widgetWithText(ListTile, 'Ветчина'));
    expect(find.text('Добавить ингредиент'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Ветчина'), findsOneWidget);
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
    await click(t, find.text('Изменить рецепт'));
    await t.enterText(find.widgetWithText(TextFormField, 'Выход, г'), '502,5');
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
  testWidgets('Расчёт учитывает выбранную версию и её выход', (t) async {
    final api = DemoApi();
    await api.post('recipes', {
      ...api.recipes.first,
      'yieldGrams': 1000,
      'notes': null,
    });
    await page(t, Calculator(api));
    expect(find.text('0,25 кг'), findsOneWidget);
    await click(t, find.textContaining('Версия 2'));
    await click(t, find.textContaining('Версия 1').last);
    expect(find.text('0,5 кг'), findsOneWidget);
    await t.enterText(find.byType(TextField), '3');
    await t.pumpAndSettle();
    expect(find.text('1,5 кг'), findsNWidgets(2));
  });
  testWidgets('Отметки сохраняются для закрытого сбора', (t) async {
    final api = DemoApi();
    api.pools.first['status'] = 'Closed';
    await page(t, Production(api, api.pools.first, () {}, (_) {}));
    await click(t, find.byType(CheckboxListTile).first);
    expect(find.textContaining('Куплено'), findsOneWidget);
    final needs = await api.get('order-pools/1/shopping-list') as List;
    expect(needs.first['purchased'], true);
  });
}
