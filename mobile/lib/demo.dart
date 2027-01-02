import 'dart:convert';
import 'api.dart';

/// Данные примера живут только до выхода из учебного режима.
class DemoApi extends ShopApi {
  @override
  bool get isDemo => true;
  @override
  Future<void> logout() async {}
  final products = <Json>[],
      ingredients = <Json>[],
      recipes = <Json>[],
      pools = <Json>[],
      orders = <Json>[];
  final bought = <String, bool>{};
  int nextPoolId = 1;
  String stamp() => clock().toUtc().toIso8601String();
  final DateTime Function() clock;
  DemoApi({DateTime Function()? now, bool examples = true})
    : clock = now ?? DateTime.now {
    if (!examples) return;
    const names = ['Сервелат', 'Ветчина', 'Рубленая'];
    const formulas = [
      {
        'Мясо': 0.50,
        'Смесь': 5,
        'Соль': 9,
        'Фосфат': 1.5,
        'Арома': 2,
        'Краситель': 0.5,
      },
      {
        'Мясо': 0.60,
        'ПЧМ': 1.2,
        'Мускат': 0.6,
        'Чеснок': 2.4,
        'Сахар': 0.9,
        'Фосфат': 2.4,
      },
      {
        'Мясо': 0.68,
        'ПЧМ': 1.36,
        'Кориандр': 1.02,
        'Кардамон': 0.68,
        'Сахар': 3.4,
        'Фосфат': 2.04,
        'Арома': 2.72,
      },
    ];
    for (int i = 0; i < 3; i++) {
      final g = i == 0 ? 500 : 600;
      products.add({
        'id': i + 1,
        'name': names[i],
        'estimatedUnitWeightGrams': g,
        'pricePerKg': 640,
        'isActive': true,
      });
      final parts = <Json>[];
      for (final e in formulas[i].entries) {
        final it = ingredients.firstWhere(
          (a) => a['name'] == e.key,
          orElse: () {
            final item = <String, dynamic>{
              'id': ingredients.length + 1,
              'name': e.key,
              'unit': e.key == 'Мясо' ? 'Kg' : 'G',
              'isActive': true,
            };
            ingredients.add(item);
            return item;
          },
        );
        parts.add({
          'ingredientId': it['id'],
          'unit': it['unit'],
          'quantity': e.value,
        });
      }
      recipes.add({
        'id': i + 1,
        'productId': i + 1,
        'name': names[i],
        'version': 1,
        'isActive': true,
        'yieldGrams': g,
        'items': parts,
        'notes': 'Предварительная раскладка',
      });
    }
    pools.add({
      'id': nextPoolId++,
      'name': 'Ближайшая партия',
      'status': 'Open',
      'products': [
        for (final p in products)
          {...p, 'productId': p['id'], 'recipeId': p['id']},
      ],
    });
    for (int i = 0; i < 5; i++) {
      final p = products[i % 3],
          q = [2, 4, 3, 6, 4][i],
          g = q * p['estimatedUnitWeightGrams'];
      orders.add({
        'id': 105 - i,
        'poolId': 1,
        'customerId': 10 + i,
        'status': i < 2 ? 'PendingReview' : 'Confirmed',
        'source': 'MaxPrivateChat',
        'updatedAt': stamp(),
        'createdAt': clock()
            .toUtc()
            .subtract(
              Duration(
                days: i == 4
                    ? 8
                    : i == 3
                    ? 1
                    : 0,
                minutes: i == 2 ? 0 : 12 + i * 27,
              ),
            )
            .toIso8601String(),
        'recipientFirstName': ['Анна', 'Павел', 'Мария', 'Иван', 'Елена'][i],
        'recipientLastName': i == 1 || i == 3 ? 'Примеров' : 'Примерова',
        'deliveryAddress': 'Сызрань, ул. Примерная, ${i + 1}',
        'recipientPhone': '+7 000 000-00-0$i',
        'estimatedTotal': g * .64,
        'items': [
          {
            'id': i + 1,
            'offerId': p['id'],
            'quantity': q,
            'estimatedWeightGrams': g,
            'pricePerKg': 640,
            'estimatedPrice': g * .64,
          },
        ],
      });
    }
  }
  List<Json> scale(Json recipe, num grams, {bool round = true}) {
    const factors = {'Kg': 1000, 'L': 1000, 'M': 100};
    final rows = <int, Json>{};
    for (final line in recipe['items']) {
      final id = line['ingredientId'] as int;
      final row = rows.putIfAbsent(
        id,
        () => {
          ...ingredients.firstWhere((x) => x['id'] == id),
          'ingredientId': id,
          'quantity': 0.0,
        },
      );
      row['quantity'] +=
          line['quantity'] *
          grams /
          recipe['yieldGrams'] *
          (factors[line['unit']] ?? 1) /
          (factors[row['unit']] ?? 1);
    }
    if (round) roundPieces(rows.values);
    return rows.values.toList();
  }

  void roundPieces(Iterable<Json> rows) {
    for (final row in rows) {
      if (row['unit'] == 'Piece') row['quantity'] = row['quantity'].ceil();
    }
  }

  @override
  Future<dynamic> get(String path) async =>
      jsonDecode(jsonEncode(_read(Uri.parse(path))));
  dynamic _read(Uri uri) {
    final a = uri.pathSegments, params = uri.queryParameters;
    final pid = int.tryParse(params['poolId'] ?? '');
    final id = a.length > 1 ? int.tryParse(a[1]) : null;
    final lists = {
      'orders': orders,
      'order-pools': pools,
      'ingredients': ingredients,
      'recipes': recipes,
      'products': products,
    };
    if (a.length == 1) {
      var rows = lists[a.first]!;
      if (a.first == 'orders') {
        rows = rows
            .where(
              (x) =>
                  (pid == null || pid == x['poolId']) &&
                  (params['includeDrafts'] != 'false' ||
                      x['status'] != 'Draft') &&
                  (params['status'] == null || x['status'] == params['status']),
            )
            .toList();
      }
      final size = int.parse(params['size'] ?? '30'),
          page = int.parse(params['page'] ?? '1');
      return {
        'total': rows.length,
        'items': rows.skip((page - 1) * size).take(size).toList(),
      };
    }
    if (a.first != 'analytics' && a.length == 2)
      return lists[a.first]!.firstWhere((x) => x['id'] == id);
    final target = a.first == 'analytics' ? pid : id;
    // Сызрань, UTC+4. Заказы учитываются по созданию, выдачи по факту передачи.
    const offset = Duration(hours: 4);
    final local = clock().toUtc().add(offset);
    final today = DateTime.utc(local.year, local.month, local.day);
    final period = params['period'];
    final from = switch (period) {
      'today' => today,
      'week' => today.subtract(Duration(days: today.weekday - 1)),
      'month' => DateTime.utc(local.year, local.month),
      'year' => DateTime.utc(local.year),
      null =>
        params['from'] == null
            ? null
            : DateTime.parse("${params['from']}T00:00:00Z"),
      _ => throw 'Неизвестный период',
    };
    final to = period != null
        ? today
        : params['to'] == null
        ? null
        : DateTime.parse("${params['to']}T00:00:00Z");
    if (from != null && to != null && from.isAfter(to)) throw 'Проверьте даты';
    final end = to?.add(const Duration(days: 1));
    bool within(String? value) {
      if (from == null && end == null) return true;
      if (value == null) return false;
      final day = DateTime.parse(value).toUtc().add(offset);
      return (from == null || !day.isBefore(from)) &&
          (end == null || day.isBefore(end));
    }

    final active = orders
        .where(
          (o) =>
              (target == null || o['poolId'] == target) &&
              within(o['createdAt']) &&
              [
                'Confirmed',
                'InProduction',
                'Ready',
                'Delivered',
              ].contains(o['status']),
        )
        .toList();
    final plan = <int, Json>{};
    for (final o in active) {
      for (final l in o['items']) {
        final p = products.firstWhere((x) => x['id'] == l['offerId']);
        final row = plan.putIfAbsent(
          p['id'],
          () => {
            'name': p['name'],
            'productId': p['id'],
            'quantity': 0,
            'estimatedWeightGrams': 0,
            'actualWeightGrams': 0,
          },
        );
        row['quantity'] += l['quantity'];
        row['estimatedWeightGrams'] += l['estimatedWeightGrams'];
        row['actualWeightGrams'] += l['actualWeightGrams'] ?? 0;
        row['estimatedGrams'] = row['estimatedWeightGrams'];
        row['actualGrams'] = row['actualWeightGrams'];
      }
    }
    num sum(Iterable<Json> rows, String k) =>
        rows.fold<num>(0, (n, o) => n + (o[k] ?? 0));
    if (['summary', 'dashboard'].contains(a.last))
      return {
        'orders': active.length,
        'estimatedTotal': sum(active, 'estimatedTotal'),
        'deliveredTotal': sum(
          orders.where(
            (x) =>
                x['status'] == 'Delivered' &&
                (target == null || x['poolId'] == target) &&
                within(x['deliveredAt']),
          ),
          'finalTotal',
        ),
        'estimatedGrams': sum(plan.values, 'estimatedWeightGrams'),
        'quantity': sum(plan.values, 'quantity'),
        'actualGrams': sum(plan.values, 'actualWeightGrams'),
      };
    if (a.last == 'production-plan') return plan.values.toList();
    if (a.last == 'products')
      return [
        for (final p in plan.values)
          {
            for (final k in [
              'name',
              'productId',
              'quantity',
              'estimatedGrams',
              'actualGrams',
            ])
              k: p[k],
          },
      ];
    final need = <int, Json>{};
    for (final row in plan.values) {
      for (final it in scale(
        recipes.firstWhere(
          (r) =>
              r['id'] ==
              pools
                  .firstWhere((p) => p['id'] == target)['products']
                  .firstWhere(
                    (o) => o['productId'] == row['productId'],
                  )['recipeId'],
        ),
        row['estimatedWeightGrams'],
        round: false,
      )) {
        final key = it['id'];
        final dest = need.putIfAbsent(
          key,
          () => {
            ...it,
            'quantity': 0,
            'purchased': bought['$target/$key'] ?? false,
          },
        );
        dest['quantity'] += it['quantity'];
      }
    }
    roundPieces(need.values);
    return need.values.toList();
  }

  @override
  Future<dynamic> put(String path, [Json? body]) => post(path, body);

  @override
  Future<void> delete(String path) async {
    final segments = Uri.parse(path).pathSegments;
    final id = int.parse(segments[1]);
    if (segments.first == 'order-pools') {
      final pool = pools.where((p) => p['id'] == id).firstOrNull;
      final clear = segments.last == 'data';
      if (pool == null) return;
      if (clear && pool['status'] == 'Open') {
        throw const ApiError(
          'Сначала закройте сбор, чтобы очистить его данные.',
        );
      }
      orders.removeWhere((o) => o['poolId'] == id);
      bought.removeWhere((key, _) => key.startsWith('$id/'));
      if (!clear) pools.remove(pool);
      return;
    }
    if (segments.first == 'recipes' && segments.last == 'permanent') {
      if (pools.any(
        (pool) =>
            (pool['products'] as List).any((offer) => offer['recipeId'] == id),
      )) {
        throw const ApiError(
          'Рецепт используется в сборе и нужен для его расчётов.',
        );
      }
      recipes.removeWhere((recipe) => recipe['id'] == id);
      return;
    }
    if (segments.first == 'recipes') {
      recipes.firstWhere((r) => r['id'] == id)['isActive'] = false;
      return;
    }
    products.firstWhere((p) => p['id'] == id)['isActive'] = false;
  }

  @override
  Future<dynamic> post(String path, [Json? body]) async {
    final u = Uri.parse(path), a = u.pathSegments, b = body ?? {};
    final id = a.length > 1 ? int.parse(a[1]) : 0;
    if (a.first == 'products') {
      if (id > 0) {
        return products.firstWhere((p) => p['id'] == id)..addAll(b);
      }
      final row = {...b, 'id': products.length + 1, 'isActive': true};
      products.add(row);
      return row;
    }
    if (a.first == 'recipes') {
      if (a.last == 'calculate')
        return scale(recipes.firstWhere((r) => r['id'] == id), b['grams']);
      final old = recipes
          .where((r) => r['productId'] == b['productId'])
          .toList();
      for (final r in old) {
        r['isActive'] = false;
      }
      recipes.add({
        ...b,
        'id':
            recipes.fold<int>(
              0,
              (max, r) => r['id'] > max ? r['id'] as int : max,
            ) +
            1,
        'version':
            old.fold<int>(
              0,
              (max, r) => r['version'] > max ? r['version'] as int : max,
            ) +
            1,
        'isActive': true,
      });
      return recipes.last;
    }
    if (a.first == 'ingredients') {
      ingredients.add({...b, 'id': ingredients.length + 1, 'isActive': true});
      return ingredients.last;
    }
    if (a.first == 'orders') {
      final o = orders.firstWhere((x) => x['id'] == id);
      switch (a.last) {
        case 'review':
          if (o['updatedAt'] != b['updatedAt'] ||
              o['status'] != 'PendingReview')
            throw 'Обновите заказ';
          o['status'] = b['approve'] ? 'Confirmed' : 'Rejected';
          o['rejectionReason'] = b['reason'];
        case 'delivery':
          o['deliveryCity'] = b['city'];
          o['quotedDeliveryFee'] = b['fee'];
        case 'weigh':
          num total = 0;
          for (final l in o['items']) {
            final g = b['items'].firstWhere(
              (x) => x['itemId'] == l['id'],
            )['actualWeightGrams'];
            l['actualWeightGrams'] = g;
            l['finalPrice'] = g * .64;
            total += g * .64;
          }
          o['finalTotal'] = total;
        default:
          o['status'] = {
            'ready': 'Ready',
            'deliver': 'Delivered',
            'cancel': 'Cancelled',
          }[a.last]!;
      }
      if (a.last == 'deliver') o['deliveredAt'] = stamp();
      final total = o['finalTotal'] ?? o['estimatedTotal'];
      o['deliveryFee'] = o['deliveryCity'] == 'Сызрань' && total >= 1000
          ? 0
          : o['quotedDeliveryFee'];
      if (o['deliveryFee'] != null) o['amountDue'] = total + o['deliveryFee'];
      o['updatedAt'] = stamp();
      return o;
    }
    if (a.first == 'order-pools') {
      if (id == 0) {
        pools.insert(0, {
          'id': nextPoolId++,
          'name': b['name'],
          'products': [
            for (final x in b['products'])
              {
                ...products.firstWhere((p) => p['id'] == x['productId']),
                'productId': x['productId'],
                'recipeId': recipes
                    .where(
                      (r) => r['productId'] == x['productId'] && r['isActive'],
                    )
                    .firstOrNull?['id'],
              },
          ],
          'status': 'Draft',
        });
        return pools.first;
      }
      final pool = pools.firstWhere((x) => x['id'] == id);
      if (a[2] == 'shopping-list') {
        bought['$id/${a.last}'] = u.queryParameters['purchased'] == 'true';
        return {};
      }
      final set = orders.where((o) => o['poolId'] == id);
      if (a.last == 'open' && pools.any((x) => x['status'] == 'Open'))
        throw 'Уже есть открытый сбор';
      if (a.last == 'open') {
        if (pool['status'] != 'Draft') throw 'Открыть можно только черновик';
        final offers = pool['products'] as List;
        final snapshot = [
          for (final offer in offers)
            recipes
                    .where(
                      (r) =>
                          r['productId'] == offer['productId'] && r['isActive'],
                    )
                    .firstOrNull?['id'] ??
                (throw 'Нет рецепта для ${offer['name']}'),
        ];
        for (var i = 0; i < offers.length; i++) {
          offers[i]['recipeId'] = snapshot[i];
        }
      }
      final closing = ['close', 'close-and-start'].contains(a.last);
      if (closing && set.any((o) => o['status'] == 'PendingReview'))
        throw 'Сначала разберите заявки';
      if (a.last == 'close-and-start' && pool['status'] != 'Open') {
        throw const ApiError('Закрыть можно только открытый сбор');
      }
      if (a.last == 'start-production' || a.last == 'close-and-start') {
        for (final o in set.where((x) => x['status'] == 'Confirmed')) {
          o['status'] = 'InProduction';
        }
      }
      if (a.last == 'ready' && set.any((o) => o['status'] == 'InProduction'))
        throw 'Остались неготовые заказы';
      if (a.last == 'complete' && set.any((o) => o['status'] == 'Ready'))
        throw 'Остались невыданные заказы';
      pool['status'] = {
        'open': 'Open',
        'close': 'Closed',
        'close-and-start': 'InProduction',
        'purchasing': 'Purchasing',
        'start-production': 'InProduction',
        'ready': 'Ready',
        'complete': 'Completed',
      }[a.last]!;
      return pool;
    }
    throw 'Недоступно в деморежиме';
  }
}
