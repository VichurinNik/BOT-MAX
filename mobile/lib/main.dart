import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'demo.dart';
import 'ui.dart';
import 'home.dart';
import 'orders.dart';
import 'calculator.dart';
import 'production.dart';
import 'recipes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Workshop());
}

class Workshop extends StatefulWidget {
  final ShopApi? initial;
  const Workshop({super.key, this.initial});
  @override
  State<Workshop> createState() => _WorkshopState();
}

class _WorkshopState extends State<Workshop> {
  ShopApi? api;
  bool loading = true;
  String? note;
  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      api = widget.initial;
      loading = false;
    } else {
      restore();
    }
  }

  Future<void> restore() async {
    try {
      api = await RealApi.restore(expire);
    } catch (_) {
      note = 'Войдите заново';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void expire() {
    if (mounted)
      setState(() {
        api = null;
        note = 'Сеанс завершён. Войдите заново.';
      });
  }

  Future<void> logoutDemo() async {
    final old = api;
    if (!mounted) return;
    setState(() {
      loading = true;
      api = null;
      note = null;
    });
    try {
      await old?.logout();
    } catch (e) {
      note = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: pine,
        primary: pine,
        secondary: clay,
        surface: paper,
      ),
      scaffoldBackgroundColor: paper,
    );
    return MaterialApp(
      key: ObjectKey(api),
      debugShowCheckedModeBanner: false,
      title: 'Мастерская',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: base.copyWith(
        dividerTheme: const DividerThemeData(color: rule, thickness: 1),
        navigationBarTheme: NavigationBarThemeData(
          labelTextStyle: WidgetStateProperty.resolveWith(
            (st) => TextStyle(
              fontSize: 12,
              fontWeight: st.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w500,
              color: st.contains(WidgetState.selected) ? pine : muted,
            ),
          ),
          iconTheme: WidgetStateProperty.resolveWith(
            (st) => IconThemeData(
              color: st.contains(WidgetState.selected) ? pine : muted,
              size: 24,
            ),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: Colors.white,
          selectedColor: pine,
          checkmarkColor: Colors.white,
          side: BorderSide.none,
          shape: const StadiumBorder(),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),

        textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
        appBarTheme: const AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(color: mint),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(color: Color(0xffd9cfce)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(60, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
      ),
      home: loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : api != null
          ? Shell(api!, logoutDemo)
          : Login((value) => setState(() => api = value), expire, note),
    );
  }
}

class Login extends StatefulWidget {
  final void Function(ShopApi) enter;
  final VoidCallback expire;
  final String? note;
  const Login(this.enter, this.expire, this.note, {super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final server = TextEditingController(),
      password = TextEditingController(),
      otp = TextEditingController();
  bool busy = false, obscure = true;
  String? error;
  @override
  void dispose() {
    server.dispose();
    password.dispose();
    otp.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (server.text.trim().isEmpty ||
        password.text.isEmpty ||
        !RegExp(r'^\d{6}$').hasMatch(otp.text.trim())) {
      setState(() => error = 'Укажите адрес, пароль и шесть цифр кода.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final client = await RealApi.login(
        server.text.trim(),
        password.text,
        otp.text.trim(),
        widget.expire,
      );
      if (mounted) widget.enter(client);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(
                  child: SizedBox(
                    width: 145,
                    height: 107,
                    child: CustomPaint(painter: DeliArt()),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Мастерская',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.1,
                  ),
                ),
                const Text(
                  'Заказы и производство',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 16),
                ),
                const SizedBox(height: 32),
                TextField(
                  controller: server,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Адрес сервера',
                    hintText: 'https://shop.example.ru',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: obscure,
                  textInputAction: TextInputAction.next,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Пароль владельца',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: obscure ? 'Показать пароль' : 'Скрыть пароль',
                      onPressed: () => setState(() => obscure = !obscure),
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: otp,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => submit(),
                  decoration: const InputDecoration(
                    labelText: 'Код из приложения 2FA',
                    prefixIcon: Icon(Icons.shield_outlined),
                  ),
                ),
                if (error != null || widget.note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error ?? widget.note!,
                      style: const TextStyle(color: clay),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'Подключаемся…' : 'Войти'),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => widget.enter(DemoApi(examples: false)),
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Открыть деморежим'),
                ),
                const Text(
                  'Вымышленные заказы без подключения к магазину',
                  style: TextStyle(color: muted, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

enum _PoolAction { clear, delete }

class Shell extends StatefulWidget {
  final ShopApi api;
  final VoidCallback logout;
  const Shell(this.api, this.logout, {super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0, epoch = 0, recipesEpoch = 0;
  int? selected;
  List<Json> pools = [];
  Json? pool;
  Object? error;
  bool loaded = false, changingPool = false;
  String? filter;
  late final AppLifecycleListener listener;
  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(
      onResume: () {
        if (ModalRoute.of(context)?.isCurrent == true && tab != 2 && tab != 4) {
          load();
        }
      },
    );
    load();
  }

  Future<void> load([int? id]) async {
    final token = ++epoch;
    try {
      final values = await widget.api.all('order-pools');
      if (!mounted || token != epoch) return;
      setState(() {
        pools = values;
        pool =
            pools.where((p) => p['id'] == (id ?? selected)).firstOrNull ??
            pools.where((p) => p['status'] == 'Open').firstOrNull ??
            pools
                .where((p) => !['Completed', 'Cancelled'].contains(p['status']))
                .firstOrNull ??
            pools.firstOrNull;
        selected = pool?['id'];
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted && token == epoch) setState(() => error = e);
    }
  }

  void navigate(int v, {String? status}) {
    if (v == tab) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      tab = v;
      filter = status;
    });
    if (v == 0 || v == 3) load();
  }

  Future<void> choose() async {
    final result = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in pools)
              ListTile(
                selected: selected == p['id'],
                title: Text(p['name']),
                subtitle: Text(
                  "№${p['id']}${p['status'] == 'Draft' ? '' : ' · ${states[p['status']]}'}",
                ),
                trailing: selected == p['id'] ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, p['id']),
              ),
          ],
        ),
      ),
    );
    if (result != null && mounted) await load(result);
  }

  Future<void> changePool(_PoolAction action) async {
    final chosen = pool;
    if (chosen == null || changingPool) return;
    final remove = action == _PoolAction.delete;
    if (!remove && chosen['status'] == 'Open') {
      tell(context, 'Сначала закройте сбор, чтобы очистить его данные.');
      return;
    }
    final name = chosen['name'];
    if (!await ask(
          context,
          remove ? 'Удалить сбор навсегда?' : 'Очистить данные сбора?',
          remove
              ? '«$name» и все его заказы, корзины, закупки и история будут удалены.'
              : 'Заказы, корзины, закупки и история сбора «$name» будут удалены. Название и ассортимент сохранятся.',
          remove ? 'Удалить сбор' : 'Очистить данные',
        ) ||
        !mounted) {
      return;
    }
    setState(() => changingPool = true);
    try {
      final path = "order-pools/${chosen['id']}";
      await widget.api.delete(remove ? path : '$path/data');
      if (!mounted) return;
      await load();
      if (mounted)
        tell(context, remove ? 'Сбор удалён' : 'Данные сбора удалены');
    } catch (e) {
      if (mounted) tell(context, e);
    } finally {
      if (mounted) setState(() => changingPool = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    final recipesTab = tab == 4;
    return Scaffold(
      appBar: recipesTab
          ? AppBar(
              centerTitle: true,
              toolbarHeight: 64,
              title: const Text('Рецепты'),
              actions: [
                IconButton(
                  tooltip: 'Обновить',
                  onPressed: () => setState(() => recipesEpoch++),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            )
          : AppBar(
              titleSpacing: 16,
              toolbarHeight: 64,
              title: Row(
                children: [
                  if (!api.isDemo)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(Icons.storefront_rounded, color: pine),
                    ),
                  if (api.isDemo)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 8,
                      ),
                      margin: const EdgeInsets.only(right: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xfffae1ce),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'ДЕМО',
                        style: TextStyle(
                          color: Color(0xff903a1f),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  Expanded(
                    child: InkWell(
                      onTap: pools.isEmpty ? null : choose,
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                pool?['name'] ?? 'Мастерская',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (pools.isNotEmpty)
                              const Icon(Icons.expand_more, size: 19),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Обновить',
                  onPressed: () => load(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
                if (tab == 1 && pool != null)
                  PopupMenuButton<_PoolAction>(
                    tooltip: 'Управление сбором',
                    enabled: !changingPool,
                    onSelected: changePool,
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _PoolAction.clear,
                        child: Text('Очистить данные сбора'),
                      ),
                      PopupMenuItem(
                        value: _PoolAction.delete,
                        child: Text('Удалить сбор'),
                      ),
                    ],
                  ),
                if (api.isDemo)
                  IconButton(
                    tooltip: 'Выйти из деморежима',
                    onPressed: () async {
                      if (await ask(
                            context,
                            'Выйти из деморежима?',
                            'Учебные изменения будут сброшены.',
                            'Выйти',
                          ) &&
                          mounted) {
                        widget.logout();
                      }
                    },
                    icon: const Icon(Icons.logout_rounded, size: 21),
                  ),
              ],
            ),
      body: SafeArea(
        child: recipesTab
            ? Recipes(api, key: ValueKey(recipesEpoch))
            : error != null
            ? retry(error, () => load())
            : !loaded
            ? const Center(child: CircularProgressIndicator())
            : KeyedSubtree(
                key: ValueKey('$tab/$epoch'),
                child: switch (tab) {
                  0 => Home(
                    api,
                    pool,
                    (value) => navigate(1, status: value),
                    () => load(),
                    navigate,
                  ),
                  1 => Orders(api, pool, pools, filter),
                  2 => Calculator(api),
                  3 => Production(api, pool, () => load(), (id) => load(id)),
                  _ => const SizedBox.shrink(),
                },
              ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 86,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: mint,
        selectedIndex: tab,
        onDestinationSelected: navigate,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard_rounded),
            label: 'Главная',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Заказы',
          ),
          NavigationDestination(
            icon: CircleAvatar(
              radius: 22,
              backgroundColor: mint,
              foregroundColor: pine,
              child: Icon(Icons.calculate_outlined, size: 29),
            ),
            selectedIcon: CircleAvatar(
              radius: 22,
              backgroundColor: pine,
              foregroundColor: Colors.white,
              child: Icon(Icons.calculate, size: 29),
            ),
            label: 'Расчёт',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Партия',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Рецепты',
          ),
        ],
      ),
    );
  }
}
