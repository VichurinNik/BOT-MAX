import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'ui.dart';

class Production extends StatefulWidget {
  const Production(
    this.api,
    this.pool,
    this.reload,
    this.choosePool, {
    super.key,
  });
  final ShopApi api;
  final Json? pool;
  final VoidCallback reload;
  final ValueChanged<int> choosePool;
  @override
  State<Production> createState() => _ProductionState();
}

class _ProductionState extends State<Production> {
  String get path => 'order-pools/${widget.pool!['id']}';
  String? get stage => widget.pool?['status'];
  bool get shopping => stage == 'Closed' || stage == 'Purchasing';
  bool busy = false;
  late Future<List<dynamic>> plan = load();
  Future<List<dynamic>> load() => Future.wait([
    widget.api.get('$path/production-plan'),
    widget.api.get('$path/shopping-list'),
  ]);
  Future<void> create() async {
    setState(() => busy = true);
    try {
      final active = (await widget.api.all(
        'products',
      )).where((p) => p['isActive']).toList();
      if (!mounted) return;
      if (active.isEmpty) {
        tell(context, 'Нет активных товаров.');
        return;
      }
      final selected = <int>{};
      var name = '';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('Новый сбор'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  decoration: const InputDecoration(labelText: 'Название'),
                  onChanged: (s) => update(() => name = s.trim()),
                ),
                section('Ассортимент'),
                for (final p in active)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p['name']),
                    value: selected.contains(p['id']),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        selected.add(p['id']);
                      } else {
                        selected.remove(p['id']);
                      }
                    }),
                  ),
                const Text(
                  'Без лимита и срока приёма. Открыть сбор можно после создания.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Назад'),
              ),
              FilledButton(
                onPressed: name.isEmpty || selected.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Создать сбор'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || ok != true) return;
      final pool = await widget.api.post('order-pools', {
        'name': name,
        'products': [
          for (final id in selected) {'productId': id},
        ],
      });
      if (mounted) widget.choosePool(pool['id']);
    } catch (e) {
      if (mounted) {
        tell(context, e);
        widget.reload();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> purchase(Json row, bool value) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.api.put('$path/shopping-list/${row['id']}?purchased=$value');
      if (mounted) setState(() => row['purchased'] = value);
    } catch (e) {
      if (mounted) {
        tell(context, e);
        widget.reload();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget advance(String label, String action, String message) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: FilledButton(
      onPressed: busy
          ? null
          : () async {
              if (!await ask(context, '$label?', message, label) || !mounted)
                return;
              setState(() => busy = true);
              try {
                await widget.api.post('$path/$action');
              } catch (e) {
                if (mounted) tell(context, e);
              }
              if (mounted) widget.reload();
            },
      child: Text(label),
    ),
  );
  Widget totals() => FutureBuilder(
    future: plan,
    builder: (context, s) {
      if (s.hasError) return retry(s.error, widget.reload);
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final products = s.data![0] as List, needs = s.data![1] as List;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          section('Заказанные позиции'),
          Panel(
            child: Column(
              children: [
                if (products.isEmpty) const Text('Пока нет принятых заказов.'),
                for (final p in products)
                  pair(
                    p['name'],
                    [
                      if (p['quantity'] > 0) '${fmt(p['quantity'])} шт.',
                      if ((p['weightGrams'] ?? 0) > 0)
                        'на вес ${weight(p['weightGrams'])}',
                    ].join(' · '),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ExpansionTile(
            title: const Text('Сырьё'),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [
              if (shopping && needs.isNotEmpty) ...[
                Text(
                  'Закуплено позиций: ${needs.where((n) => n['purchased'] == true).length} из ${needs.length}',
                  style: const TextStyle(
                    color: leaf,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value:
                      needs.where((n) => n['purchased'] == true).length /
                      needs.length,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(6),
                  color: leaf,
                  backgroundColor: rule,
                ),
                const SizedBox(height: 10),
              ],
              Text(
                stage == 'Open'
                    ? 'Предварительно по принятым заказам. При закрытии список сохранится.'
                    : shopping
                    ? 'Отметьте купленное до начала производства.'
                    : 'Сохранённый список закупок.',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 10),
              Panel(
                child: Column(
                  children: [
                    if (needs.isEmpty) const Text('Список закупок пуст.'),
                    for (final n in needs)
                      if (shopping)
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: n['purchased'] == true,
                            title: Text(n['name']),
                            subtitle: Text(
                              '${fmt(n['quantity'])} ${unit(n['unit'])}${n['purchased'] == true ? ' · Куплено' : ''}',
                            ),
                            onChanged: busy
                                ? null
                                : (v) => purchase(n, v == true),
                          ),
                        )
                      else
                        pair(
                          n['name'],
                          '${fmt(n['quantity'])} ${unit(n['unit'])}${n['purchased'] == true ? ' · Куплено' : ''}',
                        ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    final pool = widget.pool;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
      children: [
        heading('Производство'),
        if (busy) const LinearProgressIndicator(),
        if (pool == null)
          const Text('Сборов пока нет.')
        else ...[
          Panel(
            color: mint,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  pool['name'],
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  "Сбор №${pool['id']}${stage == 'Draft' ? '' : ' · ${states[stage]}'}",
                ),
                if (pool['deadline'] != null)
                  Text('Приём до ${when(pool['deadline'])}'),
                const SizedBox(height: 8),
                if (stage == 'Draft') ...[
                  for (final p in pool['products'])
                    pair(
                      p['name'],
                      p['pricePerKg'] == null
                          ? '${money(p['pricePerPiece'])}/шт.'
                          : '${money(p['pricePerKg'])}/кг',
                    ),
                  advance(
                    'Открыть сбор',
                    'open',
                    'Цены и рецепты зафиксируются. Покупатели в MAX получат объявление.',
                  ),
                ],
                if (stage == 'Open')
                  advance(
                    'Закрыть сбор',
                    'close-and-start',
                    'Приём заказов закончится, корзины покупателей очистятся. Принятые заказы сразу перейдут в производство.',
                  ),
                if (stage == 'Closed')
                  advance(
                    'Перейти к закупке',
                    'purchasing',
                    'Список сырья останется доступен для отметок.',
                  ),
                if (shopping)
                  advance(
                    'Начать производство',
                    'start-production',
                    'Изменять отметки закупок станет нельзя. Принятые заказы перейдут в производство.',
                  ),
                if (stage == 'InProduction')
                  advance(
                    'Партия готова',
                    'ready',
                    'После этого можно будет отмечать выдачу готовых заказов.',
                  ),
                if (stage == 'Ready')
                  advance(
                    'Завершить сбор',
                    'complete',
                    'Проверьте, что все заказы выданы.',
                  ),
              ],
            ),
          ),
          if (stage != 'Draft' && stage != 'Cancelled') totals(),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: busy ? null : create,
          icon: const Icon(Icons.add),
          label: const Text('Новый сбор'),
        ),
      ],
    );
  }
}
