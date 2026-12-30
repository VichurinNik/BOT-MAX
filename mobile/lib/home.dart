import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'ui.dart';

class Home extends StatefulWidget {
  final ShopApi api;
  final Json? pool;
  final void Function(String?) open;
  final Future<void> Function() refresh;
  final ValueChanged<int> navigate;
  const Home(
    this.api,
    this.pool,
    this.open,
    this.refresh,
    this.navigate, {
    super.key,
  });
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
            Row(
              children: [
                Expanded(child: heading('Мастерская')),
                IconButton.filledTonal(
                  tooltip: 'Статистика за период',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => Stats(widget.api)),
                  ),
                  icon: const Icon(Icons.bar_chart_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (rows.isEmpty) ...[
              const Panel(
                color: grape,
                child: Column(
                  children: [
                    SizedBox(
                      width: 176,
                      height: 128,
                      child: CustomPaint(painter: DeliArt()),
                    ),
                    Text(
                      'Первый сбор',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Выберите товары для партии и откройте приём заказов.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => widget.navigate(3),
                icon: const Icon(Icons.add),
                label: const Text('Перейти к созданию сбора'),
              ),
            ] else ...[
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [grape, pine],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                padding: const EdgeInsets.fromLTRB(19, 16, 16, 18),
                child: DefaultTextStyle(
                  style: const TextStyle(
                    fontFamily: 'Roboto',
                    color: Colors.white,
                    fontSize: 15,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Сбор №${widget.pool!['id']}  ·  ${states[widget.pool!['status']]}',
                                  style: const TextStyle(
                                    color: gold,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                const Text('План продаж'),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    money(d['estimatedTotal']),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 36,
                                      letterSpacing: -1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 104,
                              child: FittedBox(
                                fit: BoxFit.contain,
                                child: SizedBox(
                                  width: 164,
                                  height: 120,
                                  child: CustomPaint(painter: DeliArt()),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(color: Colors.white24, height: 28),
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
              const SizedBox(height: 12),
              Material(
                color: pending > 0
                    ? const Color(0xffffebcc)
                    : const Color(0xffe4f2e9),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => widget.open('PendingReview'),
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: pending > 0
                              ? const Color(0xff98431a)
                              : leaf,
                          child: FittedBox(
                            child: Text(
                              '$pending',
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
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
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                pending > 0
                                    ? 'Пока вне плана закупок'
                                    : 'Новых заявок нет',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_rounded),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                shortcut(
                  'Калькулятор',
                  Icons.calculate_outlined,
                  () => widget.navigate(2),
                ),
                const SizedBox(width: 10),
                shortcut(
                  'К закупкам',
                  Icons.inventory_2_outlined,
                  () => widget.navigate(3),
                ),
              ],
            ),
            if (rows.isNotEmpty) ...[
              section('К изготовлению'),
              Panel(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(
                  children: [
                    if (plan.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('План появится после одобрения заказов.'),
                      ),
                    ProductBars(plan),
                    const Divider(height: 18),
                    pair('Общий выход', weight(d['estimatedGrams'])),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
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
  Widget shortcut(String label, IconData icon, VoidCallback tap) => Expanded(
    child: OutlinedButton(
      onPressed: tap,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        side: const BorderSide(color: rule),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ],
      ),
    ),
  );
  Widget metric(String title, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(color: Color(0xfff8d7dc), fontSize: 13),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );
}

/// Иллюстрация на доске в координатах 164 × 120.
class DeliArt extends CustomPainter {
  const DeliArt();
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 164, size.height / 120);
    final brush = Paint();
    void oval(double x, double y, double w, double h, int color) => c.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: w, height: h),
      brush..color = Color(color),
    );
    void box(double l, double t, double w, double h, double r, int color) =>
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, t, w, h),
            Radius.circular(r),
          ),
          brush..color = Color(color),
        );
    c.translate(80, 62);
    c.rotate(-.30);
    box(-65, -37, 122, 85, 24, 0xffa64f29);
    box(42, -8, 44, 26, 12, 0xffbc6731);
    box(42, -13, 44, 26, 12, 0xfff0ac62);
    oval(74, 0, 9, 9, 0xff773426);
    box(-65, -42, 122, 85, 24, 0xffffc57b);
    for (int i = 0; i < 8; i++) {
      box(-52 + i % 3 * 9, -32 + i * 9, 68 + (i % 4) * 6, 1.4, 1, 0x55d38444);
    }
    oval(-12, 6, 104, 51, 0x55964428);
    box(-55, -31, 91, 49, 24, 0xff943337);
    box(-50, -29, 81, 39, 19, 0xffbc4140);
    box(-38, -24, 49, 5, 3, 0xffe86f53);
    for (int i = 0; i < 3; i++) {
      box(-31 + i * 15, -30, 2, 47, 1, 0x88ffb87d);
    }
    void slice(double x, double y, double tilt) {
      c.save();
      c.translate(x, y);
      c.rotate(tilt);
      oval(0, 3, 47, 51, 0xff8e2932);
      oval(0, 0, 47, 51, 0xffffd6a5);
      oval(0, 0, 43, 47, 0xffd3433d);
      for (final p in const [
        Offset(0, 4),
        Offset(-10, -13),
        Offset(13, 10),
        Offset(4, -17),
        Offset(-14, 1),
        Offset(-4, 16),
        Offset(11, -8),
        Offset(-10, 10),
        Offset(-4, -6),
        Offset(14, 1),
        Offset(6, 12),
        Offset(4, -4),
      ]) {
        oval(p.dx, p.dy, 4 + p.dx.abs() % 3, 4, 0xffffdfb4);
      }
      c.restore();
    }

    slice(22, -6, 0);
    slice(32, 12, .35);
    slice(10, 21, -.35);
    c.translate(-55, 26);
    c.rotate(-.2);
    box(0, 0, 43, 2, 1, 0xff2a583b);
    for (int i = 0; i < 5; i++) {
      for (final side in [-1, 1]) {
        c.save();
        c.translate(4 + i * 7, 1);
        c.rotate(side * .72);
        oval(7, 0, 17, 5, side == 1 ? 0xff387346 : 0xff629746);
        c.restore();
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(DeliArt oldDelegate) => false;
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
                label: filterText(
                  e.value,
                  q == 'period=${e.key}' ||
                      e.key == 'range' && q.startsWith('from'),
                ),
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
                      const Divider(height: 18),
                      pair('Выдано без доставки', money(d['deliveredTotal'])),
                      if (d['averageCheck'] != null)
                        pair('Средний чек', money(d['averageCheck'])),
                      if (d['repeatCustomers'] != null)
                        pair('Повторные покупатели', fmt(d['repeatCustomers'])),
                      if (d['cancelled'] != null)
                        pair('Отменено заказов', fmt(d['cancelled'])),
                    ],
                  ),
                ),
                section('План по товарам'),
                Panel(
                  child: Column(
                    children: [
                      if (s.data![1].isEmpty)
                        const Text('Нет продаж за период'),
                      ProductBars(s.data![1], weightField: 'estimatedGrams'),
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
