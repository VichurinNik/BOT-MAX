import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/demo.dart';

void main() {
  late DemoApi api;
  setUp(() {
    api = DemoApi(now: () => DateTime.utc(2026, 12, 16, 12));
  });
  test('День, неделя с понедельника, месяц и пустой диапазон', () async {
    for (final e in {
      'period=today': 1,
      'period=week': 2,
      'period=month': 3,
      'from=2026-01-01&to=2026-01-02': 0,
    }.entries) {
      expect(
        (await api.get('analytics/dashboard?${e.key}'))['orders'],
        e.value,
      );
      expect(await api.get('analytics/products?${e.key}'), hasLength(e.value));
    }
    expect((await api.get('order-pools/1/summary'))['orders'], 3);
  });
  test('Границы суток Сызрани и выдача ранее принятого заказа', () async {
    api.orders[2]['createdAt'] = '2026-12-15T20:00:00Z';
    api.orders[3]['createdAt'] = '2026-12-16T19:59:59.999Z';
    api.orders[4].addAll({
      'createdAt': '2026-12-15T19:59:59Z',
      'deliveredAt': '2026-12-16T12:00:00Z',
      'status': 'Delivered',
      'finalTotal': 900,
    });
    final d = await api.get(
      'analytics/dashboard?from=2026-12-16&to=2026-12-16',
    );
    expect(d['orders'], 2);
    expect(d['deliveredTotal'], 900);
    expect(
      (await api.get(
        'analytics/dashboard?from=2026-12-15&to=2026-12-15',
      ))['deliveredTotal'],
      0,
    );
    expect(
      await api.get('analytics/products?from=2026-12-17&to=2026-12-17'),
      isEmpty,
    );
  });
}
