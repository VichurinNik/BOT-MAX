import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

const ink = Color(0xff291e24),
    pine = Color(0xff782338),
    clay = Color(0xffaa381e),
    muted = Color(0xff70626a),
    paper = Color(0xfffaf7f3),
    mint = Color(0xfffae6e3),
    grape = Color(0xff51152a),
    gold = Color(0xffffd497),
    leaf = Color(0xff1a674b),
    rule = Color(0xffeae2df);
String fmt(num? v) =>
    v == null ? '—' : NumberFormat('#,##0.######', 'ru').format(v);
String money(num? v) =>
    v == null ? '—' : '${NumberFormat('#,##0.##', 'ru').format(v)} ₽';
String weight(num? grams) => grams == null
    ? '—'
    : grams >= 1000
    ? '${fmt(grams / 1000)} кг'
    : '${fmt(grams)} г';
String unit(String key) =>
    const {
      'G': 'г',
      'Kg': 'кг',
      'Piece': 'шт.',
      'Ml': 'мл',
      'L': 'л',
      'M': 'м',
      'Cm': 'см',
    }[key] ??
    key;
void tell(BuildContext context, Object msg) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg.toString())));
  }
}

Widget heading(String title) => Padding(
  padding: const EdgeInsets.only(top: 6, bottom: 16),
  child: Text(
    title,
    style: const TextStyle(
      fontSize: 29,
      fontWeight: FontWeight.w800,
      letterSpacing: -.9,
      height: 1.14,
      color: ink,
    ),
  ),
);

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color, this.padding});
  final Widget child;
  final Color? color;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color == null ? rule : Colors.transparent),
    ),
    child: child,
  );
}

String when(String? raw) {
  final value = DateTime.tryParse(raw ?? '');
  return value == null
      ? '—'
      : DateFormat(
          'd MMM y • HH:mm',
          'ru',
        ).format(value.toUtc().add(const Duration(hours: 4)));
}

const states = {
  'Draft': 'Черновик',
  'PendingReview': 'На рассмотрении',
  'Confirmed': 'Принят',
  'Rejected': 'Отклонён',
  'Cancelled': 'Отменён',
  'InProduction': 'В производстве',
  'Ready': 'Готов',
  'Delivered': 'Выдан',
  'Open': 'Открыт',
  'Closed': 'Закрыт',
  'Purchasing': 'Закупка',
  'Completed': 'Завершён',
};
Widget section(String s) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 10),
  child: Text(
    s,
    style: const TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w700,
      letterSpacing: -.4,
    ),
  ),
);
Widget pair(String s, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(
    children: [
      Expanded(child: Text(s, style: const TextStyle(fontSize: 15))),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          v,
          style: const TextStyle(fontWeight: FontWeight.w700),
          textAlign: TextAlign.end,
        ),
      ),
    ],
  ),
);
Widget retry(Object? error, VoidCallback run) => Center(
  child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cloud_off_outlined, size: 40),
        const SizedBox(height: 16),
        Text('$error', textAlign: TextAlign.center),
        TextButton(onPressed: run, child: const Text('Повторить')),
      ],
    ),
  ),
);
Future<bool> ask(
  BuildContext c,
  String title,
  String body,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Назад'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class StatusTag extends StatelessWidget {
  const StatusTag(this.status, {super.key});
  final String? status;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      'PendingReview' ||
      'Purchasing' => (const Color(0xffffebc9), const Color(0xff89400a)),
      'Confirmed' || 'Ready' || 'Open' => (const Color(0xffdef2e7), leaf),
      'Rejected' || 'Cancelled' => (mint, clay),
      'InProduction' => (const Color(0xffe6e9ff), const Color(0xff434787)),
      _ => (paper, muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        states[status] ?? '—',
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class ProductBars extends StatelessWidget {
  const ProductBars(
    this.rows, {
    super.key,
    this.weightField = 'estimatedWeightGrams',
  });
  final String weightField;
  final List rows;
  @override
  Widget build(BuildContext context) {
    final total = rows.fold<double>(
      0,
      (sum, p) => sum + (p[weightField] as num? ?? 0),
    );
    const colors = [
      pine,
      Color(0xffd26a41),
      Color(0xff428276),
      Color(0xffc28a2f),
    ];
    return Column(
      children: [
        for (final (i, p) in rows.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        p['name'],
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    if ((p['quantity'] ?? 0) > 0)
                      Text(
                        '${fmt(p['quantity'])} шт.',
                        style: const TextStyle(color: muted),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        weight(p[weightField]),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                if (total > 0) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (p[weightField] ?? 0) / total,
                    color: colors[i % colors.length],
                    backgroundColor: paper,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(8),
                    semanticsLabel: 'Доля по весу',
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

Text filterText(String title, bool selected) => Text(
  title,
  style: TextStyle(
    fontFamily: 'Roboto',
    fontWeight: FontWeight.w600,
    fontSize: 14,
    color: selected ? Colors.white : ink,
  ),
);
