import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'ui.dart';

typedef _Body =
    Widget Function(
      Json product,
      Json? recipe,
      List<Json> ingredients,
      VoidCallback refresh,
    );

/// Одна и та же версия должна быть доступна в редакторе и для пробного расчёта.
class RecipeBrowser extends StatefulWidget {
  const RecipeBrowser(
    this.api,
    this.title,
    this.body, {
    super.key,
    this.withIngredients = false,
  });
  final ShopApi api;
  final String title;
  final _Body body;
  final bool withIngredients;
  @override
  State<RecipeBrowser> createState() => _RecipeBrowserState();
}

class _RecipeBrowserState extends State<RecipeBrowser> {
  int? productId, recipeId;
  late Future<List<List<Json>>> catalog = load();
  Future<List<List<Json>>> load() => Future.wait([
    widget.api.all('products'),
    widget.api.all('recipes'),
    if (widget.withIngredients) widget.api.all('ingredients'),
  ]);
  Future<void> refresh() async {
    setState(() {
      recipeId = null;
      catalog = load();
    });
    try {
      await catalog;
    } catch (_) {
      /* FutureBuilder показывает ошибку. */
    }
  }

  Widget selector(
    String label,
    Json selected,
    List<Json> rows,
    String Function(Json) name,
    ValueChanged<int?> select,
  ) => DropdownButtonFormField<int>(
    key: ValueKey('$label-${selected['id']}'),
    initialValue: selected['id'],
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final row in rows)
        DropdownMenuItem<int>(
          value: row['id'],
          child: Text(name(row), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: select,
  );

  Future<void> editProduct([Json? product]) async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => _ProductEditor(widget.api, product)),
    );
    if (!mounted || id == null) return;
    productId = id;
    await refresh();
  }

  Future<void> archiveProduct(Json product) async {
    if (!await ask(
          context,
          'Убрать товар из каталога?',
          '«${product['name']}» исчезнет из списка активных товаров. История сохранится.',
          'В архив',
        ) ||
        !mounted)
      return;
    try {
      await widget.api.delete('products/${product['id']}');
      if (mounted) await refresh();
    } catch (e) {
      if (mounted) tell(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: catalog,
    builder: (context, s) {
      if (s.connectionState != ConnectionState.done)
        return const Center(child: CircularProgressIndicator());
      if (s.hasError) return retry(s.error, refresh);
      final products = s.data![0].where((p) => p['isActive'] == true).toList();
      final product =
          products.where((p) => p['id'] == productId).firstOrNull ??
          products.firstOrNull;
      final versions =
          s.data![1].where((r) => r['productId'] == product?['id']).toList()
            ..sort((a, b) => b['version'].compareTo(a['version']));
      final recipe =
          versions.where((r) => r['id'] == recipeId).firstOrNull ??
          versions.where((r) => r['isActive'] == true).firstOrNull ??
          versions.firstOrNull;
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
          children: [
            heading(widget.title),
            if (widget.withIngredients) ...[
              FilledButton.icon(
                onPressed: () => editProduct(),
                icon: const Icon(Icons.add),
                label: const Text('Добавить товар'),
              ),
              Wrap(
                spacing: 8,
                children: [
                  if (product != null)
                    TextButton(
                      onPressed: () => editProduct(product),
                      child: const Text('Изменить товар'),
                    ),
                  if (product != null)
                    TextButton(
                      onPressed: () => archiveProduct(product),
                      child: const Text('В архив'),
                    ),
                  TextButton(
                    child: const Text('Все рецепты'),
                    onPressed: () async {
                      final rows = <(Json, Json?)>[];
                      for (final p in products) {
                        final versions =
                            s.data![1]
                                .where((r) => r['productId'] == p['id'])
                                .toList()
                              ..sort(
                                (a, b) => b['version'].compareTo(a['version']),
                              );
                        if (versions.isEmpty) rows.add((p, null));
                        for (final r in versions) {
                          rows.add((p, r));
                        }
                      }
                      final row = await Navigator.push<(Json, Json?)>(
                        context,
                        MaterialPageRoute(
                          builder: (page) => Scaffold(
                            appBar: AppBar(title: const Text('Все рецепты')),
                            body: rows.isEmpty
                                ? const Center(child: Text('Пока нет товаров'))
                                : ListView.builder(
                                    itemCount: rows.length,
                                    itemBuilder: (_, index) {
                                      final (p, r) = rows[index];
                                      return ListTile(
                                        title: Text(p['name']),
                                        subtitle: Text(
                                          r == null
                                              ? 'Создать первый рецепт'
                                              : "${r['name']} · версия ${r['version']} · ${r['isActive'] == true ? 'действует' : 'неактивна'}",
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                        onTap: () =>
                                            Navigator.pop(page, rows[index]),
                                      );
                                    },
                                  ),
                          ),
                        ),
                      );
                      if (!context.mounted || row == null) return;
                      setState(() {
                        productId = row.$1['id'];
                        recipeId = row.$2?['id'];
                      });
                      final changed = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              _Editor(widget.api, row.$1, row.$2, s.data![2]),
                        ),
                      );
                      if (mounted && changed == true) await refresh();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (product == null)
              const Text('Нет активных товаров.')
            else ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    selector(
                      'Товар',
                      product,
                      products,
                      (p) => p['name'],
                      (id) => setState(() {
                        productId = id;
                        recipeId = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    if (recipe == null)
                      const Text('Нет рецепта для этого товара.')
                    else ...[
                      selector(
                        'Рецепт',
                        recipe,
                        versions,
                        (r) =>
                            'Версия ${r['version']}${r['isActive'] ? ' • действует' : ''} · ${r['name']}',
                        (id) => setState(() => recipeId = id),
                      ),
                      if (recipe['isActive'] != true ||
                          (recipe['notes'] ?? '').toString().contains(
                            'Предварительная',
                          ))
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            recipe['isActive'] == true ||
                                    recipe['name'].startsWith('Черновик') ||
                                    !versions.any((r) => r['isActive'])
                                ? 'Предварительная раскладка'
                                : 'Архивная версия',
                            style: const TextStyle(
                              color: clay,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              widget.body(
                product,
                recipe,
                widget.withIngredients ? s.data![2] : [],
                refresh,
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _ProductEditor extends StatefulWidget {
  const _ProductEditor(this.api, this.product);
  final ShopApi api;
  final Json? product;
  @override
  State<_ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<_ProductEditor> {
  final form = GlobalKey<FormState>();
  late bool perPiece =
      widget.product == null || widget.product?['pricePerPiece'] != null;
  late final fields = <String, TextEditingController>{
    for (final key in [
      'name',
      'pricePerKg',
      'pricePerPiece',
      'estimatedUnitWeightGrams',
      'description',
    ])
      key: TextEditingController(text: widget.product?[key]?.toString() ?? ''),
  };
  bool busy = false;

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String value(String key) => fields[key]!.text.trim();
  num? number(String key) => num.tryParse(value(key).replaceAll(',', '.'));

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    final id = widget.product?['id'];
    final body = <String, dynamic>{
      'name': value('name'),
      'pricePerKg': perPiece ? null : number('pricePerKg'),
      'pricePerPiece': perPiece ? number('pricePerPiece') : null,
      'estimatedUnitWeightGrams': number('estimatedUnitWeightGrams'),
      'description': value('description'),
      'aliases': widget.product?['aliases'],
      'categoryId': widget.product?['categoryId'],
      'imageUrl': widget.product?['imageUrl'],
    };
    try {
      final result = id == null
          ? await widget.api.post('products', body)
          : await widget.api.put('products/$id', body);
      if (mounted) Navigator.pop(context, result['id'] as int);
    } catch (e) {
      if (!mounted) return;
      tell(context, e);
      setState(() => busy = false);
    }
  }

  Widget field(
    String key,
    String label, {
    bool decimal = false,
    bool optional = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: ValueKey(key),
        enabled: !busy,
        controller: fields[key],
        keyboardType: decimal
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(labelText: label),
        validator: (_) {
          if (value(key).isEmpty) return optional ? null : 'Заполните поле';
          if (!decimal) return null;
          final n = number(key);
          if (n == null || !n.isFinite || n <= 0 || n > 100000000)
            return 'Укажите число больше нуля';
          if (key.startsWith('price') &&
              !RegExp(r'^\d+([.,]\d{1,2})?$').hasMatch(value(key))) {
            return 'Укажите цену с точностью до копейки';
          }
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.product == null ? 'Новый товар' : 'Изменить товар'),
    ),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          field('name', 'Название'),
          DropdownButtonFormField<bool>(
            initialValue: perPiece,
            decoration: const InputDecoration(
              labelText: 'Как рассчитывается цена',
            ),
            items: const [
              DropdownMenuItem(value: false, child: Text('За килограмм')),
              DropdownMenuItem(value: true, child: Text('За штуку')),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() => perPiece = value!),
          ),
          const SizedBox(height: 12),
          field(
            perPiece ? 'pricePerPiece' : 'pricePerKg',
            perPiece ? 'Цена за штуку, ₽' : 'Цена за кг, ₽',
            decimal: true,
          ),
          field(
            'estimatedUnitWeightGrams',
            'Примерный вес штуки, г',
            decimal: true,
          ),
          field('description', 'Описание', optional: true),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(busy ? 'Сохранение…' : 'Сохранить товар'),
          ),
        ],
      ),
    ),
  );
}

class Recipes extends StatelessWidget {
  const Recipes(this.api, {super.key});
  final ShopApi api;
  @override
  Widget build(BuildContext context) => RecipeBrowser(
    api,
    'Рецепты',
    withIngredients: true,
    (product, recipe, ingredients, refresh) {
      Future<void> edit(Json? source) async {
        final changed = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => _Editor(api, product, source, ingredients),
          ),
        );
        if (context.mounted && changed == true) refresh();
      }

      final names = {for (final i in ingredients) i['id']: i['name']};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recipe != null) ...[
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    recipe['name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  pair('Выход', weight(recipe['yieldGrams'])),
                  const Divider(),
                  for (final part in recipe['items'])
                    pair(
                      names[part['ingredientId']] ?? '№${part['ingredientId']}',
                      '${fmt(part['quantity'])} ${unit(part['unit'])}',
                    ),
                  for (final key in ['description', 'notes'])
                    if ((recipe[key] ?? '') != '')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          recipe[key],
                          style: const TextStyle(color: muted),
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => edit(recipe),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Изменить рецепт'),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton.icon(
            onPressed: () => edit(null),
            icon: const Icon(Icons.add),
            label: const Text('Создать рецепт'),
          ),
        ],
      );
    },
  );
}

const _units = [
  ['Kg', 'G'],
  ['Ml', 'L'],
  ['M', 'Cm'],
  ['Piece'],
];
Widget _unitField(
  String current,
  Iterable<String> units,
  ValueChanged<String> select,
) => DropdownButtonFormField<String>(
  initialValue: current,
  decoration: const InputDecoration(labelText: 'Ед.'),
  items: [
    for (final u in units) DropdownMenuItem(value: u, child: Text(unit(u))),
  ],
  onChanged: (u) => select(u!),
);

class _Editor extends StatefulWidget {
  const _Editor(this.api, this.product, this.recipe, this.ingredients);
  final ShopApi api;
  final Json product;
  final Json? recipe;
  final List<Json> ingredients;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final Json draft = {
    'name': widget.product['name'],
    'productId': widget.product['id'],
    'items': <Json>[],
    ...?widget.recipe,
  };
  late final parts = [
    for (final item in draft['items']) <String, dynamic>{...item},
  ];
  bool busy = false;
  final form = GlobalKey<FormState>();
  bool verifySave = false;
  bool sameRecipe(Json saved, Json body) {
    for (final key in [
      'productId',
      'name',
      'description',
      'notes',
      'yieldGrams',
    ]) {
      if (saved[key] != body[key]) return false;
    }
    final rows = (saved['items'] as List).toList();
    for (final part in body['items']) {
      final i = rows.indexWhere(
        (r) => [
          'ingredientId',
          'quantity',
          'unit',
          'notes',
        ].every((k) => r[k] == part[k]),
      );
      if (i < 0) return false;
      rows.removeAt(i);
    }
    return rows.isEmpty;
  }

  Future<void> add() async {
    final chosen = await showDialog<Json>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Ингредиент'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, <String, dynamic>{}),
            child: const Text(
              '+ Внести в справочник',
              style: TextStyle(color: pine, fontWeight: FontWeight.bold),
            ),
          ),
          for (final i in widget.ingredients)
            if (i['isActive'] == true)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, i),
                child: Text("${i['name']} · ${unit(i['unit'])}"),
              ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    var ingredient = chosen;
    if (chosen.isEmpty) {
      var name = '', measure = 'G';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Новый ингредиент'),
          scrollable: true,
          content: Column(
            children: [
              TextField(
                decoration: const InputDecoration(labelText: 'Название'),
                onChanged: (s) => name = s.trim(),
              ),
              const SizedBox(height: 12),
              _unitField(measure, _units.expand((g) => g), (u) => measure = u),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Добавить в справочник'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
      if (name.isEmpty) {
        tell(context, 'Укажите название ингредиента');
        return;
      }
      setState(() => busy = true);
      try {
        final match = (await widget.api.all('ingredients'))
            .where(
              (i) =>
                  i['isActive'] == true &&
                  i['unit'] == measure &&
                  i['name'].toString().toLowerCase() == name.toLowerCase(),
            )
            .firstOrNull;
        ingredient =
            match ??
            await widget.api.post('ingredients', {
              'name': name,
              'unit': measure,
            });
        if (!mounted) return;
        if (!widget.ingredients.any((i) => i['id'] == ingredient['id']))
          widget.ingredients.add(ingredient);
      } catch (e) {
        if (mounted) tell(context, e);
        return;
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
    setState(
      () => parts.add({
        'ingredientId': ingredient['id'],
        'unit': ingredient['unit'],
      }),
    );
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (parts.isEmpty) {
      tell(context, 'Добавьте ингредиенты');
      return;
    }
    setState(() => busy = true);
    try {
      final body = <String, dynamic>{
        for (final k in [
          'productId',
          'name',
          'description',
          'notes',
          'yieldGrams',
        ])
          k: draft[k],
        'items': [
          for (final p in parts)
            {
              for (final k in ['ingredientId', 'quantity', 'unit', 'notes'])
                k: p[k],
            },
        ],
      };
      if (verifySave) {
        final active = (await widget.api.all('recipes'))
            .where(
              (r) =>
                  r['productId'] == body['productId'] && r['isActive'] == true,
            )
            .firstOrNull;
        if (!mounted) return;
        if (active != null && sameRecipe(active, body)) {
          Navigator.pop(context, true);
          return;
        }
        if (!await ask(
          context,
          'Сохранить новую версию?',
          'Состав на сервере отличается от формы. Проверьте данные перед повторной отправкой.',
          'Сохранить',
        )) {
          if (mounted) setState(() => busy = false);
          return;
        }
      }
      verifySave = true;
      if (widget.recipe == null) {
        await widget.api.post('recipes', body);
      } else {
        await widget.api.put('recipes/${widget.recipe!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      tell(context, e);
      setState(() => busy = false);
    }
  }

  Widget amount(Json row, String key, String label) {
    num? parse(String? s) => num.tryParse((s ?? '').replaceAll(',', '.'));
    return TextFormField(
      initialValue: (row[key] ?? '').toString().replaceAll('.', ','),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      validator: (s) {
        final n = parse(s);
        return n != null && n > 0 && n <= 100000000 ? null : 'Проверьте число';
      },
      onChanged: (s) => row[key] = parse(s),
    );
  }

  Widget item(Json p) {
    final i = widget.ingredients
        .where((i) => i['id'] == p['ingredientId'])
        .firstOrNull;
    return Padding(
      key: ObjectKey(p),
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    i?['name'] ?? '№${p['ingredientId']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Убрать ингредиент',
                  onPressed: () => setState(() => parts.remove(p)),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: amount(p, 'quantity', 'Количество')),
                const SizedBox(width: 10),
                SizedBox(
                  width: 88,
                  child: _unitField(
                    p['unit'],
                    _units.firstWhere((g) => g.contains(p['unit'])),
                    (u) => p['unit'] = u,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.product['name'])),
      body: AbsorbPointer(
        absorbing: busy,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading('Новая версия'),
                const Text(
                  'После сохранения версия станет действующей. В уже открытых сборах останутся прежние рецепты и цены.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Название рецепта',
                  ),
                  initialValue: draft['name'],
                  validator: (s) =>
                      (s ?? '').trim().isEmpty ? 'Укажите название' : null,
                  onChanged: (v) => draft['name'] = v.trim(),
                ),
                const SizedBox(height: 12),
                amount(draft, 'yieldGrams', 'Выход, г'),
                const SizedBox(height: 12),
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Примечание'),
                  initialValue: draft['notes'],
                  maxLines: null,
                  onChanged: (v) => draft['notes'] = v,
                ),
                section('Ингредиенты'),
                ...parts.map(item),
                OutlinedButton.icon(
                  onPressed: add,
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить ингредиент'),
                ),
                if (busy) const LinearProgressIndicator(),
                FilledButton(
                  onPressed: save,
                  child: const Text('Сохранить новую версию'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
