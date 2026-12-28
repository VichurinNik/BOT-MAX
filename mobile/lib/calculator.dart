import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'recipes.dart';
import 'ui.dart';

class Calculator extends StatelessWidget {
  const Calculator(this.api, {super.key});
  final ShopApi api;
  @override
  Widget build(BuildContext context) =>
      RecipeBrowser(api, 'Расчёт', (product, recipe, _, _) {
        final grams = product['estimatedUnitWeightGrams'] as num?;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (grams == null || grams <= 0)
              const Text('Не указан вес штуки в карточке товара.'),
            if (recipe != null && grams != null && grams > 0)
              _Portions(api, recipe['id'], grams, key: ValueKey(recipe['id'])),
          ],
        );
      });
}

class _Portions extends StatefulWidget {
  const _Portions(this.api, this.id, this.grams, {super.key});
  final ShopApi api;
  final int id;
  final num grams;
  @override
  State<_Portions> createState() => _PortionsState();
}

class _PortionsState extends State<_Portions> {
  final count = TextEditingController(text: '1');
  int pieces = 1;
  num get output => num.parse((pieces * widget.grams).toStringAsFixed(6));
  bool get valid => pieces > 0 && output <= 100000000;
  late Future<dynamic> result;
  @override
  void initState() {
    super.initState();
    calculate();
  }

  @override
  void dispose() {
    count.dispose();
    super.dispose();
  }

  void calculate() {
    if (valid)
      result = widget.api.post('recipes/${widget.id}/calculate', {
        'grams': output,
      });
  }

  void change(int n) {
    setState(() {
      pieces = n;
      calculate();
    });
  }

  void step(int delta) {
    count.text = '${pieces + delta}';
    change(pieces + delta);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Panel(
        color: mint,
        child: Column(
          children: [
            Row(
              children: [
                IconButton.filled(
                  tooltip: 'Убрать штуку',
                  onPressed: pieces > 1 ? () => step(-1) : null,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: TextField(
                    controller: count,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: pine,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Штук',
                      floatingLabelAlignment: FloatingLabelAlignment.center,
                      border: InputBorder.none,
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(9),
                    ],
                    onChanged: (s) => change(int.tryParse(s) ?? 0),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Добавить штуку',
                  onPressed: pieces < 999999999 ? () => step(1) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const Divider(),
            pair('Вес штуки', weight(widget.grams)),
            if (valid)
              pair('Общий выход', weight(output))
            else
              Text(
                pieces == 0
                    ? 'Введите целое число от 1'
                    : 'Выход превышает 100 000 кг',
                style: const TextStyle(color: clay),
              ),
          ],
        ),
      ),
      if (valid) ...[
        section('Ингредиенты'),
        FutureBuilder<dynamic>(
          future: result,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done)
              return const LinearProgressIndicator();
            if (s.hasError) return retry(s.error, () => setState(calculate));
            return Panel(
              child: Column(
                children: [
                  for (final row in s.data as List)
                    pair(
                      row['name'],
                      '${fmt(row['quantity'])} ${unit(row['unit'])}',
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        const Text(
          'Расчёт не меняет заказы и закупки.',
          style: TextStyle(color: muted),
        ),
      ],
    ],
  );
}
