import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'ui.dart';

String recipient(Json o) {
  final parts = [
    o['recipientFirstName'],
    o['recipientLastName'],
  ].whereType<String>().join(' ').trim();
  return parts.isEmpty ? 'Покупатель №${o['customerId']}' : parts;
}

String itemName(Json pool, Json line) =>
    (pool['products'] as List)
        .cast<Json>()
        .where((x) => x['id'] == line['offerId'])
        .firstOrNull?['name'] ??
    'Позиция №${line['offerId']}';
String lineTitle(Json pool, Json l) =>
    "${itemName(pool, l)} · ${[if ((l['quantity'] ?? 0) > 0) '${l['quantity']} шт.', if ((l['weightGrams'] ?? 0) > 0) weight(l['weightGrams'])].join(' + ')}";

class Orders extends StatefulWidget {
  final ShopApi api;
  final Json? pool;
  final List<Json> pools;
  final String? filter;
  const Orders(this.api, this.pool, this.pools, this.filter, {super.key});
  @override
  State<Orders> createState() => _OrdersState();
}

class _OrdersState extends State<Orders> {
  String? status;
  bool all = false;
  int page = 1;
  static const size = 15;
  Timer? poll;
  late Future<dynamic> data;
  @override
  void initState() {
    super.initState();
    status = widget.filter;
    data = fetch();
    poll = Timer.periodic(const Duration(seconds: 40), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)
        refresh();
    });
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<dynamic> fetch() => widget.api.get(
    'orders?sort=review&page=$page&size=$size${all || widget.pool == null ? "" : "&poolId=${widget.pool!['id']}"}${status == null ? "" : "&status=$status"}',
  );
  Future<void> refresh() async {
    if (!mounted) return;
    setState(() {
      data = fetch();
    });
    try {
      await data;
    } catch (_) {
      /* FutureBuilder displays the error. */
    }
  }

  Future<void> open(Json o) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => OrderDetails(widget.api, o['id'])),
    );
    if (mounted) await refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            Expanded(child: heading('Заказы')),
            FilterChip(
              label: const Text('Все сборы'),
              selected: all,
              onSelected: (v) {
                all = v;
                page = 1;
                refresh();
              },
            ),
          ],
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            for (final st in [
              null,
              'PendingReview',
              'Confirmed',
              'InProduction',
              'Ready',
              'Delivered',
              'Rejected',
              'Cancelled',
              'Draft',
            ])
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: Text(states[st] ?? 'Все'),
                  selected: status == st,
                  onSelected: (_) {
                    status = st;
                    page = 1;
                    refresh();
                  },
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder(
          future: data,
          builder: (c, s) {
            if (s.hasError) return retry(s.error, refresh);
            if (s.connectionState != ConnectionState.done)
              return const Center(child: CircularProgressIndicator());
            final rows = (s.data['items'] as List).cast<Json>();
            final pages = (s.data['total'] / size).ceil();
            return RefreshIndicator(
              onRefresh: refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  if (rows.isEmpty)
                    const Panel(
                      child: Text(
                        'Здесь пока нет заказов. Попробуйте другой фильтр.',
                      ),
                    ),
                  for (final o in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: () => open(o),
                        borderRadius: BorderRadius.circular(22),
                        child: Panel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '№${o['id']} · сбор ${o['poolId']}',
                                      style: const TextStyle(
                                        color: muted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      states[o['status']] ?? '—',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: o['status'] == 'PendingReview'
                                            ? clay
                                            : pine,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                              Text(
                                recipient(o),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 19,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                (o['items'] as List)
                                    .cast<Json>()
                                    .map(
                                      (l) => lineTitle(
                                        widget.pools
                                                .where(
                                                  (p) => p['id'] == o['poolId'],
                                                )
                                                .firstOrNull ??
                                            {'products': []},
                                        l,
                                      ),
                                    )
                                    .join(', '),
                              ),
                              const Divider(height: 24),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      when(o['createdAt']),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${o['finalTotal'] == null ? "≈ " : ""}${money(o['amountDue'] ?? o['finalTotal'] ?? o['estimatedTotal'])}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right, size: 20),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (pages > 1 || page > 1)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          onPressed: page == 1
                              ? null
                              : () {
                                  page--;
                                  refresh();
                                },
                          icon: const Icon(Icons.arrow_back),
                        ),
                        Text('$page / $pages'),
                        IconButton(
                          onPressed: page >= pages
                              ? null
                              : () {
                                  page++;
                                  refresh();
                                },
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );
}

class OrderDetails extends StatefulWidget {
  final ShopApi api;
  final int id;
  const OrderDetails(this.api, this.id, {super.key});
  @override
  State<OrderDetails> createState() => _OrderDetailsState();
}

class _OrderDetailsState extends State<OrderDetails> {
  late Future<List<Json>> data = fetch();
  bool busy = false;
  late final AppLifecycleListener listener;
  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(
      onResume: () {
        if (!busy && ModalRoute.of(context)?.isCurrent == true) refresh();
      },
    );
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  String get path => 'orders/${widget.id}';
  Future<List<Json>> fetch() async {
    final Json o = await widget.api.get(path);
    final Json pool = await widget.api.get('order-pools/${o['poolId']}');
    return [o, pool];
  }

  void refresh() {
    if (mounted)
      setState(() {
        data = fetch();
      });
  }

  Future<void> action(String endpoint, [Json? body, bool put = false]) async {
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      if (put) {
        await widget.api.put('$path/$endpoint', body);
      } else {
        await widget.api.post('$path/$endpoint', body);
      }
      if (mounted) tell(context, 'Изменения сохранены');
    } catch (e) {
      if (mounted) tell(context, e);
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          data = fetch();
        });
    }
  }

  Future<List<String>?> form(
    String title,
    List<String> labels,
    List<String> defaults, {
    int numbersFrom = 999,
    bool zero = false,
  }) async {
    final values = List.of(defaults);
    final key = GlobalKey<FormState>();
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < labels.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextFormField(
                    initialValue: defaults[i],
                    onChanged: (v) => values[i] = v.trim(),
                    keyboardType: i >= numbersFrom
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                    decoration: InputDecoration(labelText: labels[i]),
                    maxLength: i >= numbersFrom ? 13 : 200,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty)
                        return 'Заполните поле';
                      if (i >= numbersFrom) {
                        final n = num.tryParse(v.replaceAll(',', '.'));
                        if (n == null ||
                            !n.isFinite ||
                            n < 0 ||
                            !zero && n == 0)
                          return 'Проверьте число';
                      }
                      return null;
                    },
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Назад'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(ctx, values);
            },
            child: Text(
              title.startsWith('Отклонить')
                  ? 'Отклонить'
                  : title.startsWith('Отменить')
                  ? 'Отменить заказ'
                  : 'Сохранить',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> decide(Json order, bool yes) async {
    final reason = yes
        ? null
        : await form('Отклонить заказ?', ['Причина для покупателя'], ['']);
    if (!yes && reason == null) return;
    if (yes &&
        !await ask(
          context,
          'Принять заказ №${widget.id}?',
          'Заказ войдёт в план производства и закупки. Покупатель получит уведомление.',
          'Принять',
        ))
      return;
    await action('review', {
      'approve': yes,
      'updatedAt': order['updatedAt'],
      'reason': reason?.first,
    });
  }

  Future<void> deliver(Json order) async {
    final values = await form(
      'Доставка',
      ['Город', 'Стоимость, ₽'],
      [
        order['deliveryCity'] ?? 'Сызрань',
        order['quotedDeliveryFee']?.toString() ?? '',
      ],
      numbersFrom: 1,
      zero: true,
    );
    if (values != null)
      await action('delivery', {
        'city': values.first,
        'fee': num.parse(values.last.replaceAll(',', '.')),
      }, true);
  }

  Future<void> weigh(Json p, List<Json> lines) async {
    final values = await form(
      'Фактический вес',
      lines.map((l) => '${itemName(p, l)}, г').toList(),
      lines.map((l) => l['actualWeightGrams']?.toString() ?? '').toList(),
      numbersFrom: 0,
    );
    if (values != null)
      await action('weigh', {
        'items': [
          for (int i = 0; i < lines.length; i++)
            {
              'itemId': lines[i]['id'],
              'actualWeightGrams': num.parse(values[i].replaceAll(',', '.')),
            },
        ],
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Заказ №${widget.id}')),
    body: SafeArea(
      child: FutureBuilder<List<Json>>(
        future: data,
        builder: (c, s) {
          if (s.hasError) return retry(s.error, refresh);
          if (s.connectionState != ConnectionState.done)
            return const Center(child: CircularProgressIndicator());
          final o = s.data![0], p = s.data![1], st = o['status'];
          final lines = (o['items'] as List).cast<Json>();
          return AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 44),
              children: [
                if (busy) const LinearProgressIndicator(),
                heading(states[st] ?? 'Заказ'),
                Text(
                  '${when(o['createdAt'])} · Сбор №${p['id']}',
                  style: const TextStyle(color: muted),
                ),
                section('Получатель'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipient(o),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 7),
                      SelectableText(
                        o['recipientPhone'] ?? 'Телефон не указан',
                      ),
                      const SizedBox(height: 6),
                      SelectableText(o['deliveryAddress'] ?? 'Адрес не указан'),
                      if (o['notes'] != null) Text(o['notes']),
                    ],
                  ),
                ),
                section('Состав заказа'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in lines) ...[
                        pair(
                          lineTitle(p, l),
                          money(l['finalPrice'] ?? l['estimatedPrice']),
                        ),
                        Text(
                          'План ${weight(l['estimatedWeightGrams'])}${l['actualWeightGrams'] == null ? "" : " · Факт ${weight(l['actualWeightGrams'])}"}',
                          style: const TextStyle(color: muted),
                        ),
                        const Divider(),
                      ],
                      pair(
                        'Товары',
                        money(o['finalTotal'] ?? o['estimatedTotal']),
                      ),
                      pair(
                        'Доставка',
                        o['deliveryFee'] == null
                            ? 'Уточняется'
                            : money(o['deliveryFee']),
                      ),
                      if (o['amountDue'] != null)
                        pair(
                          o['finalTotal'] == null ? 'К оплате ≈' : 'К оплате',
                          money(o['amountDue']),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (st == 'PendingReview') ...[
                  FilledButton(
                    onPressed: () => decide(o, true),
                    child: const Text('Принять в работу'),
                  ),
                  TextButton(
                    onPressed: () => decide(o, false),
                    child: const Text(
                      'Отклонить',
                      style: TextStyle(color: clay),
                    ),
                  ),
                ],
                if (st == 'Rejected')
                  Text(o['rejectionReason'] ?? 'Отклонено владельцем'),
                if (st == 'Draft' && o['source'] == 'Manual')
                  FilledButton(
                    onPressed: () async {
                      if (await ask(
                        c,
                        'Подтвердить заказ?',
                        'Он попадёт в план производства.',
                        'Подтвердить',
                      ))
                        await action('confirm');
                    },
                    child: const Text('Подтвердить'),
                  ),
                if (['Confirmed', 'InProduction', 'Ready'].contains(st))
                  OutlinedButton.icon(
                    onPressed: () => deliver(o),
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: const Text('Указать доставку'),
                  ),
                if (st == 'InProduction') ...[
                  if (o['deliveryFee'] == null)
                    const Text(
                      'Для готовности укажите доставку. Если бесплатно, введите 0 ₽.',
                    ),
                  OutlinedButton(
                    onPressed: () => weigh(p, lines),
                    child: const Text('Ввести фактический вес'),
                  ),
                  FilledButton(
                    onPressed: o['finalTotal'] == null || o['amountDue'] == null
                        ? null
                        : () async {
                            if (await ask(
                              c,
                              'Заказ готов?',
                              'Покупатель получит сообщение о готовности.',
                              'Готов',
                            ))
                              await action('ready');
                          },
                    child: const Text('Отметить готовым'),
                  ),
                ],
                if (st == 'Ready')
                  p['status'] == 'Ready'
                      ? FilledButton(
                          onPressed: () async {
                            if (await ask(
                              c,
                              'Заказ передан?',
                              'Убедитесь, что покупатель получил заказ.',
                              'Выдан',
                            ))
                              await action('deliver');
                          },
                          child: const Text('Отметить выданным'),
                        )
                      : const Text('Сначала отметьте готовность всей партии.'),
                if (st == 'Confirmed')
                  TextButton(
                    onPressed: () async {
                      final r = await form(
                        'Отменить заказ?',
                        ['Причина отмены'],
                        [''],
                      );
                      if (r != null)
                        await action(
                          'cancel?updatedAt=${Uri.encodeQueryComponent(o["updatedAt"])}&reason=${Uri.encodeQueryComponent(r.first)}',
                        );
                    },
                    child: const Text(
                      'Отменить заказ',
                      style: TextStyle(color: clay),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
