import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/demo.dart';
import 'package:masterskaya/main.dart';

void main() {
  testWidgets(
    'Владелец одобряет заявку один раз и сразу видит изменение плана',
    (tester) async {
      final demo = DemoApi();
      await tester.pumpWidget(Workshop(initial: demo));
      await tester.pumpAndSettle();
      expect((await demo.get('order-pools/1/summary'))['orders'], 3);
      Future<void> tap(String title) async {
        final findTitle = find.text(title).first;
        if (find.text(title).evaluate().isEmpty) {
          await tester.drag(find.byType(ListView).last, const Offset(0, -400));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(findTitle);
        await tester.pumpAndSettle();
        await tester.tap(findTitle);
        await tester.pumpAndSettle();
      }

      await tap('На рассмотрении');
      await tap('Анна Примерова');
      await tap('Принять в работу');
      await tap('Принять');
      expect(find.text('Принят'), findsOneWidget);
      expect((await demo.get('order-pools/1/summary'))['orders'], 4);
      expect(find.text('Принять в работу'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Анна Примерова'), findsNothing);
      await tap('Павел Примеров');
      await tap('Отклонить');
      await tester.enterText(
        find.byType(TextFormField),
        'Нет возможности доставить',
      );
      await tester.tap(find.text('Отклонить').last);
      await tester.pumpAndSettle();
      expect(find.text('Отклонён'), findsOneWidget);
      expect((await demo.get('order-pools/1/summary'))['orders'], 4);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test('Смешанные единицы и округление штучных ингредиентов', () {
    final demo = DemoApi();
    demo.ingredients.add({'id': 100, 'name': 'Оболочка', 'unit': 'Piece'});
    final result = demo.scale({
      'items': [
        {'ingredientId': 1, 'quantity': 500, 'unit': 'G'},
        {'ingredientId': 1, 'quantity': .1, 'unit': 'Kg'},
        {'ingredientId': 100, 'quantity': 0.5, 'unit': 'Piece'},
      ],
      'yieldGrams': 500,
    }, 500);
    expect(result.first['quantity'], closeTo(.6, .0001));
    expect(result.last['quantity'], 1);
  });
  test('Демонстрация полного цикла и расчёта по фактическому весу', () async {
    final api = DemoApi();
    await expectLater(api.post('order-pools/1/close'), throwsA(anything));
    for (final o in api.orders.where((e) => e['status'] == 'PendingReview')) {
      await api.post('orders/${o['id']}/review', {
        'approve': true,
        'updatedAt': o['updatedAt'],
      });
    }
    await api.post('order-pools/1/close');
    await api.post('order-pools/1/start-production');
    for (final o in api.orders) {
      final id = o['id'];
      await api.put('orders/$id/delivery', {'city': 'Сызрань', 'fee': 100});
      await api.post('orders/$id/weigh', {
        'items': [
          {'itemId': o['items'][0]['id'], 'actualWeightGrams': 1500},
        ],
      });
      expect(o['amountDue'], 1060);
      await api.post('orders/$id/ready');
    }
    await api.post('order-pools/1/ready');
    for (final o in api.orders) {
      await api.post('orders/${o['id']}/deliver');
    }
    await api.post('order-pools/1/complete');
    expect(
      (await api.get('analytics/dashboard?period=today'))['deliveredTotal'],
      4800,
    );
  });
}
