import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

const ink = Color(0xff192f2b),
    pine = Color(0xff175746),
    clay = Color(0xffc45131),
    muted = Color(0xff64736d),
    paper = Color(0xfff7f6f0),
    mint = Color(0xffe0eee5);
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
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: ink.withValues(alpha: .06)),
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
      Expanded(child: Text(s)),
      const SizedBox(width: 8),
      Flexible(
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
