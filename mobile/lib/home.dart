import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'ui.dart';

class Home extends StatefulWidget {
  final ShopApi api;
  final Json? pool;
  final void Function(String?) open;
  final Future<void> Function() refresh;
  const Home(this.api, this.pool, this.open, this.refresh, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late Future<List<dynamic>> data;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    data = read();
    timer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)
        setState(() {
          data = read();
        });
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<List<dynamic>> read() {
    final id = widget.pool?['id'];
    if (id == null) return Future.value([]);
    final base = 'order-pools/$id';
    return Future.wait([
      widget.api.get('$base/summary'),
      widget.api.get('orders?poolId=$id&status=PendingReview&size=1'),
      widget.api.get('$base/production-plan'),
      if (!['Draft', 'Cancelled'].contains(widget.pool?['status']))
        widget.api.get('$base/shopping-list'),
    ]);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: data,
    builder: (context, s) {
      if (s.hasError) return retry(s.error, widget.refresh);
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final rows = s.data!;
      final Json d = rows.isEmpty ? {} : rows[0];
      final pending = rows.isEmpty ? 0 : rows[1]['total'];
      final plan = rows.isEmpty ? <Json>[] : (rows[2] as List).cast<Json>();
      final meat = rows.length < 4
          ? null
          : (rows[3] as List)
                .cast<Json>()
                .where((e) => e['name'].toString().toLowerCase() == 'мясо')
                .firstOrNull;
      return RefreshIndicator(
        onRefresh: widget.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 46),
          children: [
            heading('Мастерская'),
            if (rows.isEmpty)
              const Panel(
                child: Text(
                  'Сборов пока нет. Создайте первый во вкладке «Партия».',
                ),
              )
            else ...[
              Panel(
                color: pine,
                padding: EdgeInsets.zero,
                child: Stack(
                  children: [
                    const Positioned(
                      top: -12,
                      right: -9,
                      child: CustomPaint(
                        size: Size(128, 120),
                        painter: _Salami(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(19),
                      child: DefaultTextStyle(
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'СБОР №${widget.pool!['id']}   /   ${states[widget.pool!['status']]?.toUpperCase()}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                color: Color(0xffc9e2ce),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text('План продаж'),
                            Padding(
                              padding: const EdgeInsets.only(right: 65),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  money(d['estimatedTotal']),
                                  style: const TextStyle(
                                    fontSize: 34,
                                    letterSpacing: -.9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const Divider(height: 30, color: Colors.white24),
                            Row(
                              children: [
                                metric('Принято', fmt(d['orders'])),
                                metric('Штук', fmt(d['quantity'])),
                                metric(
                                  'Мясо',
                                  meat == null
                                      ? '—'
                                      : '${fmt(meat['quantity'])} ${unit(meat['unit'])}',
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => widget.open('PendingReview'),
                borderRadius: BorderRadius.circular(22),
                child: Panel(
                  color: const Color(0xfff9e6d6),
                  child: Row(
                    children: [
                      Container(
                        height: 43,
                        width: 43,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: clay,
                        ),
                        child: Text(
                          '$pending',
                          style: const TextStyle(
                            fontSize: 21,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'На рассмотрении',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              pending == 0
                                  ? 'Новых заявок нет'
                                  : 'Не включены в закупки',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xff82432b),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_rounded, color: clay),
                    ],
                  ),
                ),
              ),
              section('К изготовлению'),
              Panel(
                child: Column(
                  children: [
                    if (plan.isEmpty)
                      const Text('План появится после одобрения заказов.'),
                    for (final p in plan)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p['name'],
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16,
                                    ),
                                  ),
                                  Text(
                                    weight(p['estimatedWeightGrams']),
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${fmt(p['quantity'])} шт.',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(),
                    pair('Общий выход', weight(d['estimatedGrams'])),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              tileColor: Colors.white,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => Stats(widget.api)),
              ),
              leading: const Icon(Icons.bar_chart_rounded, color: pine),
              title: const Text('Статистика за период'),
              trailing: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      );
    },
  );
  Widget metric(String title, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(color: Color(0xffbedacb), fontSize: 13),
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ],
    ),
  );
}

class _Salami extends CustomPainter {
  const _Salami();
  @override
  void paint(Canvas c, Size size) {
    final p = Paint();
    c.translate(69, 56);
    c.rotate(-.45);
    for (int i = 0; i < 3; i++) {
      c.translate(-12, 6);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 61, height: 69),
        p..color = const Color(0xfff4bc91),
      );
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 55, height: 63),
        p..color = const Color(0xffbe5037),
      );
      for (final o in const [
        Offset(0, 4),
        Offset(-10, -18),
        Offset(16, 9),
        Offset(4, -22),
        Offset(-17, 1),
        Offset(-4, 20),
        Offset(14, -10),
        Offset(-13, 13),
        Offset(-4, -8),
        Offset(9, 19),
      ]) {
        c.drawCircle(o, 2.9, p..color = const Color(0xffffd8b4));
      }
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}

class Stats extends StatefulWidget {
  final ShopApi api;
  const Stats(this.api, {super.key});
  @override
  State<Stats> createState() => _StatsState();
}

class _StatsState extends State<Stats> {
  String q = 'period=month';
  late Future<List<dynamic>> data = read();
  Future<List<dynamic>> read() => Future.wait([
    widget.api.get('analytics/dashboard?$q'),
    widget.api.get('analytics/products?$q'),
  ]);
  void change(String v) => setState(() {
    q = v;
    data = read();
  });
  Future<void> range() async {
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (dates != null && mounted)
      change(
        'from=${dates.start.toIso8601String().substring(0, 10)}&to=${dates.end.toIso8601String().substring(0, 10)}',
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Статистика')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final e in {
              'today': 'День',
              'week': 'Неделя',
              'month': 'Месяц',
              'range': 'Даты',
            }.entries)
              ChoiceChip(
                showCheckmark: false,
                label: Text(e.value),
                selected:
                    q == 'period=${e.key}' ||
                    e.key == 'range' && q.startsWith('from'),
                onSelected: (_) =>
                    e.key == 'range' ? range() : change('period=${e.key}'),
              ),
          ],
        ),
        if (q.startsWith('from'))
          Text(q.substring(5, 15) + ' — ' + q.substring(19)),
        const SizedBox(height: 16),
        FutureBuilder<List<dynamic>>(
          future: data,
          builder: (c, s) {
            if (s.hasError) return retry(s.error, () => change(q));
            if (s.connectionState != ConnectionState.done)
              return const Center(child: CircularProgressIndicator());
            final d = s.data![0];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Panel(
                  child: Column(
                    children: [
                      pair('Заказов', fmt(d['orders'])),
                      pair('Штук', fmt(d['quantity'])),
                      pair('Вес по плану', weight(d['estimatedGrams'])),
                      pair('Фактический вес', weight(d['actualGrams'])),
                      pair('План продаж', money(d['estimatedTotal'])),
                      pair('Выдано на сумму', money(d['deliveredTotal'])),
                    ],
                  ),
                ),
                section('По товарам'),
                Panel(
                  child: Column(
                    children: [
                      if (s.data![1].isEmpty)
                        const Text('Нет продаж за период'),
                      for (final p in s.data![1])
                        pair(
                          p['name'],
                          '${p['quantity']} шт. · ${weight(p['estimatedGrams'])}',
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
