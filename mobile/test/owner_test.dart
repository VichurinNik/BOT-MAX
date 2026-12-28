import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/main.dart';
import 'package:masterskaya/demo.dart';

void main() {
  testWidgets('Открывается учебная партия, расчёт отделён от закупок', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = DemoApi();
    await tester.pumpWidget(Workshop(initial: api));
    await tester.pumpAndSettle();
    expect(find.text('На рассмотрении'), findsWidgets);
    await tester.tap(find.text('Расчёт').last);
    await tester.pumpAndSettle();
    expect(find.text('Ингредиенты'), findsOneWidget);
    await tester.tap(find.byTooltip('Добавить штуку'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsWidgets);
    for (final title in ['Партия', 'Рецепты', 'Заказы', 'Главная']) {
      await tester.tap(find.text(title).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  test('два изделия по 600 г требуют 1,36 кг мяса', () async {
    final api = DemoApi();
    final list = await api.post('recipes/3/calculate', {'grams': 1200});
    expect(
      list.firstWhere((e) => e['name'] == 'Мясо')['quantity'],
      closeTo(1.36, 0.00001),
    );
  });
}
