import 'dart:async';
import 'package:flutter/services.dart';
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
  final markingReady = <int>{};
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
    'orders?includeDrafts=false&sort=review&page=$page&size=$size${all || widget.pool == null ? "" : "&poolId=${widget.pool!['id']}"}${status == null ? "" : "&status=$status"}',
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

  Future<void> search() async {
    final poolId = all ? null : widget.pool?['id'];
    final selected = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _FindOrder(widget.api, poolId, status),
    );
    if (mounted && selected != null) await open(selected);
  }

  Future<void> markReady(Json order) async {
    final id = order['id'] as int;
    if (markingReady.contains(id)) return;
    if (order['finalTotal'] == null || order['amountDue'] == null) {
      await open(order);
      return;
    }
    if (!await ask(
          context,
          'Заказ готов?',
          'Покупатель получит сообщение о готовности.',
          'Готов',
        ) ||
        !mounted ||
        markingReady.contains(id)) {
      return;
    }
    setState(() => markingReady.add(id));
    try {
      await widget.api.post('orders/$id/ready');
      if (mounted) await refresh();
    } catch (e) {
      if (mounted) tell(context, e);
    } finally {
      if (mounted) setState(() => markingReady.remove(id));
    }
  }

  Future<void> open(Json o) async {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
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
            IconButton(
              tooltip: 'Найти заказ',
              onPressed: search,
              icon: const Icon(Icons.search_rounded, color: pine),
            ),
            const SizedBox(width: 12),
            FilterChip(
              label: filterText('Все сборы', all),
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
      const SizedBox(height: 10),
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
            ])
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: filterText(states[st] ?? 'Все', status == st),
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
          key: ValueKey((status, all, page)),
          future: data,
          builder: (c, s) {
            if (s.hasError) return retry(s.error, refresh);
            if (!s.hasData)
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
                    Panel(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.receipt_long_outlined,
                            size: 38,
                            color: muted,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Заказов пока нет',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (status != null || page > 1)
                            TextButton(
                              onPressed: () {
                                status = null;
                                page = 1;
                                refresh();
                              },
                              child: const Text('Показать все статусы'),
                            ),
                        ],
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
                                  Expanded(
                                    flex: 2,
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: StatusTag(o['status']),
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
                              if (o['status'] == 'InProduction')
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: markingReady.contains(o['id'])
                                        ? null
                                        : () => markReady(o),
                                    icon: const Icon(Icons.check),
                                    label: const Text('Отметить готовым'),
                                  ),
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

class _ContactLine extends StatefulWidget {
  const _ContactLine(this.icon, this.value, this.label, this.placeholder);
  final IconData icon;
  final String? value;
  final String label, placeholder;
  @override
  State<_ContactLine> createState() => _ContactLineState();
}

class _ContactLineState extends State<_ContactLine> {
  bool copied = false;
  @override
  Widget build(BuildContext context) {
    final text = widget.value?.trim() ?? '';
    return Row(
      children: [
        Icon(widget.icon, size: 20, color: muted),
        const SizedBox(width: 10),
        Expanded(
          child: SelectableText(
            text.isEmpty ? widget.placeholder : text,
            style: const TextStyle(fontSize: 16),
          ),
        ),
        if (text.isNotEmpty)
          IconButton(
            tooltip: copied ? 'Скопировано' : 'Скопировать ${widget.label}',
            icon: Icon(
              copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 20,
              color: pine,
            ),
            onPressed: () async {
              try {
                await Clipboard.setData(ClipboardData(text: text));
                if (!mounted) return;
                setState(() => copied = true);
                await Future<void>.delayed(const Duration(seconds: 2));
                if (mounted) setState(() => copied = false);
              } on PlatformException {
                if (context.mounted)
                  tell(context, 'Выделите текст и скопируйте вручную');
              }
            },
          ),
      ],
    );
  }
}

class _OrderAmount extends StatelessWidget {
  const _OrderAmount(this.order);
  final Json order;
  @override
  Widget build(BuildContext context) {
    final estimate = order['finalTotal'] == null;
    final due = order['amountDue'];
    final amount = due ?? order['finalTotal'] ?? order['estimatedTotal'];
    return Row(
      children: [
        Expanded(
          child: Text(
            due == null ? 'Товары без доставки' : 'К оплате',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            "${estimate && amount != null ? '≈ ' : ''}${money(amount)}",
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: pine,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _OrderItem extends StatelessWidget {
  const _OrderItem(this.pool, this.line);
  final Json pool, line;
  @override
  Widget build(BuildContext context) {
    final qty = line['quantity'] ?? 0;
    final grams = line['weightGrams'] ?? 0;
    final actual = line['actualWeightGrams'];
    final info = [
      if (qty > 0) '${fmt(qty)} шт.',
      if (grams > 0) 'на вес ${weight(grams)}',
      'План ${weight(line['estimatedWeightGrams'])}',
      if (actual != null) 'Факт ${weight(actual)}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  itemName(pool, line),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  money(line['finalPrice'] ?? line['estimatedPrice']),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            info.join('  ·  '),
            style: const TextStyle(color: muted, fontSize: 15),
          ),
        ],
      ),
    );
  }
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
          final review = st == 'PendingReview';
          return AbsorbPointer(
            absorbing: busy,
            child: LayoutBuilder(
              builder: (context, bounds) {
                final wide =
                    bounds.maxWidth >= 360 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 18;
                final pinned =
                    bounds.maxHeight >= 480 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 24;
                final approve = FilledButton(
                  onPressed: busy ? null : () => decide(o, true),
                  child: const Text(
                    'Принять в работу',
                    textAlign: TextAlign.center,
                  ),
                );
                final reject = TextButton(
                  onPressed: busy ? null : () => decide(o, false),
                  child: const Text(
                    'Отклонить',
                    style: TextStyle(color: clay, fontFamily: 'Roboto'),
                  ),
                );
                final actions = Material(
                  color: Colors.white,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _OrderAmount(o),
                            const SizedBox(height: 10),
                            if (wide)
                              Row(
                                children: [
                                  reject,
                                  const SizedBox(width: 10),
                                  Expanded(child: approve),
                                ],
                              )
                            else ...[
                              approve,
                              reject,
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
                return Column(
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              StatusTag(st),
                              Text(
                                '${when(o['createdAt'])} · Сбор №${p['id']}',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          section('Состав заказа'),
                          Panel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final l in lines) ...[
                                  _OrderItem(p, l),
                                  const Divider(height: 18),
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
                                if (!review && o['amountDue'] != null) ...[
                                  const Divider(height: 20),
                                  _OrderAmount(o),
                                ],
                              ],
                            ),
                          ),
                          section('Получатель'),
                          Panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  recipient(o),
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _ContactLine(
                                  Icons.phone_outlined,
                                  o['recipientPhone'],
                                  'телефон',
                                  'Телефон не указан',
                                ),
                                const Divider(height: 12),
                                _ContactLine(
                                  Icons.place_outlined,
                                  o['deliveryAddress'],
                                  'адрес',
                                  'Адрес не указан',
                                ),
                                if ((o['notes'] as String?)
                                        ?.trim()
                                        .isNotEmpty ==
                                    true) ...[
                                  const Divider(height: 18),
                                  Text(
                                    o['notes'],
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          if (review && !pinned) actions,
                          if (st == 'Rejected')
                            Text(
                              o['rejectionReason'] ?? 'Отклонено владельцем',
                            ),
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
                          if ([
                            'Confirmed',
                            'InProduction',
                            'Ready',
                          ].contains(st))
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
                              onPressed:
                                  o['finalTotal'] == null ||
                                      o['amountDue'] == null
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
                                : const Text(
                                    'Сначала отметьте готовность всей партии.',
                                  ),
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
                    ),
                    if (review && pinned) actions,
                  ],
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

/// Ищем на телефоне только в пределах выбранного сбора и статуса.
/// Текст запроса с именем или номером телефона не попадает в URL.
class _FindOrder extends StatefulWidget {
  const _FindOrder(this.api, this.poolId, this.status);
  final ShopApi api;
  final int? poolId;
  final String? status;
  @override
  State<_FindOrder> createState() => _FindOrderState();
}

class _FindOrderState extends State<_FindOrder> {
  String query = '';
  late Future<List<Json>> rows = load();
  Future<List<Json>> load() => widget.api.all(
    'orders?includeDrafts=false&sort=review${widget.poolId == null ? '' : '&poolId=${widget.poolId}'}${widget.status == null ? '' : '&status=${widget.status}'}',
  );
  bool matches(Json o) {
    final digits = query.replaceAll(RegExp(r'[^0-9]'), '');
    final phone = (o['recipientPhone'] as String? ?? '').replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    return recipient(o).toLowerCase().contains(query) ||
        '№${o['id']}'.contains(query) ||
        (digits.isNotEmpty &&
            !query.contains(RegExp(r'[а-яёa-z№]')) &&
            phone.contains(digits));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      children: [
        ListTile(
          title: const Text(
            'Поиск заказов',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          subtitle: Text(
            "${widget.poolId == null ? 'Все сборы' : 'Сбор №${widget.poolId}'} · ${states[widget.status] ?? 'Все статусы'}",
          ),
          trailing: IconButton(
            tooltip: 'Закрыть поиск',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              hintText: 'Имя, телефон или № заказа',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Json>>(
            future: rows,
            builder: (c, s) {
              if (s.hasError)
                return retry(s.error, () => setState(() => rows = load()));
              if (!s.hasData)
                return const Center(child: CircularProgressIndicator());
              final result = s.data!.where(matches).toList();
              if (result.isEmpty)
                return const Center(child: Text('Заказы не найдены'));
              return ListView.builder(
                key: ValueKey(query),
                itemCount: result.length,
                itemBuilder: (c, i) {
                  final o = result[i];
                  return ListTile(
                    title: Text(recipient(o)),
                    subtitle: Text("№${o['id']} · ${when(o['createdAt'])}"),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, o),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
