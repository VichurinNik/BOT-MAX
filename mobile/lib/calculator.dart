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

  void step(int delta) => select(pieces + delta);
  void select(int n) {
    FocusManager.instance.primaryFocus?.unfocus();
    count.text = '$n';
    change(n);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Panel(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            const Text(
              'Количество, шт.',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filled(
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  tooltip: 'Убрать штуку',
                  onPressed: pieces > 1 ? () => step(-1) : null,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: TextField(
                      onTap: () => count.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: count.text.length,
                      ),
                      controller: count,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: pine,
                      ),
                      decoration: const InputDecoration(
                        fillColor: paper,
                        contentPadding: EdgeInsets.zero,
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
                ),
                IconButton.filled(
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  tooltip: 'Добавить штуку',
                  onPressed: pieces < 999999999 ? () => step(1) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final n in const [1, 5, 10, 20])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: EdgeInsets.zero,
                          backgroundColor: pieces == n ? pine : paper,
                          foregroundColor: pieces == n ? Colors.white : pine,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => select(n),
                        child: Text(
                          '$n',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            pair('Вес штуки', weight(widget.grams)),
            if (valid)
              Panel(
                color: mint,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: pair('Общий выход', weight(output)),
              )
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
                  for (final (i, row) in (s.data as List).indexed) ...[
                    if (i > 0) const Divider(height: 10),
                    pair(
                      row['name'],
                      '${fmt(row['quantity'])} ${unit(row['unit'])}',
                    ),
                  ],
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
