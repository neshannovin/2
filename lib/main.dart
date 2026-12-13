import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'classroom/class_ui.dart';
import 'classroom/sync.dart';
import 'core/applog.dart';
import 'core/store.dart';
import 'data/vocab.dart';
import 'ui/autumn.dart';
import 'ui/common.dart';
import 'ui/pages.dart';
import 'ui/winter.dart';
import 'ui/space.dart';
import 'cosmos/kahkeshan_home.dart';
import 'groups/group_service.dart';
import 'core/cloud.dart';
import 'ui/auth_ui.dart';
import 'series/series_ui.dart';
import 'ui/vocab_ui.dart';

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) {
      FlutterError.presentError(d);
      AppLog.w('FlutterError: ${d.exceptionAsString()}\n${d.stack ?? ''}');
    };
    PlatformDispatcher.instance.onError = (e, st) {
      AppLog.w('Uncaught: $e\n$st');
      return true;
    };
    // Show a frame immediately (the Windows window appears only after the
    // first frame); heavy initialisation happens inside BootApp.
    runApp(const BootApp());
  }, (e, st) => AppLog.w('Zone error: $e\n$st'));
}

/// Start-up screen: initialises storage and content with timeouts and shows a
/// readable error (instead of an invisible window) if anything goes wrong.
class BootApp extends StatefulWidget {
  const BootApp({super.key});
  @override
  State<BootApp> createState() => _BootAppState();
}

class _BootAppState extends State<BootApp> {
  bool ready = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() => error = null);
    await AppLog.init();
    try {
      AppLog.w('boot: storage');
      await Store.init().timeout(const Duration(seconds: 15));
      Space.load();
      AppLog.w('boot: account + vocabulary (parallel)');
      // v4.2: the vocabulary (isolate JSON parsing) loads while the account
      // session is restored; authRefresh never holds the first screen for
      // more than 0.7 s – it finishes in the background and the UI reacts.
      final vocab = Vocab.load().timeout(const Duration(seconds: 20));
      try {
        await Cloud.init();
        Cloud.afterMerge.add(Space.load); // galaxy theme caches
        Groups.loadCache();
        await Cloud.resume().timeout(const Duration(milliseconds: 700), onTimeout: () {});
      } catch (e) {
        AppLog.w('boot: account skipped: $e');
      }
      await vocab;
      AppLog.w('boot: ready');
      if (mounted) setState(() => ready = true);
    } catch (e, st) {
      AppLog.w('boot failed: $e\n$st');
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _resetData() async {
    // shared_preferences on Windows: %APPDATA%\<CompanyName>\<ProductName>\shared_preferences.json
    final base = Platform.environment['APPDATA'] ?? '';
    final sep = Platform.pathSeparator;
    for (final d in ['Shavix${sep}Shavix', 'com.shavix${sep}shavix', 'Shavix${sep}shavix']) {
      try {
        final f = File('$base$sep$d${sep}shared_preferences.json');
        if (await f.exists()) {
          await f.rename('${f.path}.bak');
          AppLog.w('settings reset: ${f.path}');
        }
      } catch (_) {}
    }
    _boot();
  }

  @override
  Widget build(BuildContext context) {
    if (ready) return const ShavixApp();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Container(
            width: double.infinity,
            decoration: const BoxDecoration(gradient: LinearGradient(colors: kAurora, begin: Alignment.topRight, end: Alignment.bottomLeft)),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(color: Colors.white.withAlpha(45), borderRadius: BorderRadius.circular(30)),
                    child: const Center(child: Text('S', style: TextStyle(fontFamily: 'AppFont', color: Colors.white, fontSize: 56, fontWeight: FontWeight.w900))),
                  ),
                  const SizedBox(height: 14),
                  const Text('Shavix', style: TextStyle(fontFamily: 'AppFont', color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 18),
                  if (error == null)
                    const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))
                  else ...[
                    const Text('راه‌اندازی برنامه با خطا روبه‌رو شد', style: TextStyle(fontFamily: 'AppFont', color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: SelectableText(error!, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ),
                    const SizedBox(height: 6),
                    SelectableText('Log: ${AppLog.dirPath}', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white60, fontSize: 11)),
                    const SizedBox(height: 14),
                    Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
                      FilledButton.tonal(onPressed: _boot, child: const Text('تلاش دوباره', style: TextStyle(fontFamily: 'AppFont'))),
                      if (Platform.isWindows)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                          onPressed: _resetData,
                          child: const Text('بازنشانی تنظیمات و تلاش دوباره', style: TextStyle(fontFamily: 'AppFont')),
                        ),
                    ]),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ShavixApp extends StatelessWidget {
  const ShavixApp({super.key});

  ThemeData _theme(Brightness b, {bool autumn = false, bool winter = false, bool space = false}) {
    final dark = b == Brightness.dark;
    final brand = autumn ? Autumn.maple : (winter ? Winter.berry : kBrand);
    final ink = autumn ? Autumn.ink : (winter ? Winter.ink : kInk);
    final scheme = autumn
        ? ColorScheme.fromSeed(seedColor: Autumn.maple, brightness: b, primary: Autumn.maple, secondary: Autumn.amber, tertiary: Autumn.wine, surface: Autumn.paper)
        : space
            ? ColorScheme.fromSeed(seedColor: Space.violet, brightness: b, primary: Space.violet, secondary: Space.cyan, tertiary: Space.magenta, surface: Space.deep)
        : winter
            ? ColorScheme.fromSeed(seedColor: Winter.pine, brightness: b, primary: Winter.berry, secondary: Winter.gold, tertiary: Winter.pine, surface: Winter.snow)
            : ColorScheme.fromSeed(seedColor: kBrand, brightness: b, primary: dark ? kBrand2 : kBrand, secondary: kPink);
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b, fontFamily: 'AppFont');
    final radius = BorderRadius.circular(autumn || winter ? 18 : 16);
    final seasonal = autumn || winter;
    return base.copyWith(
      extensions: [ShavixLook(autumn: autumn, winter: winter, space: space)],
      scaffoldBackgroundColor: (seasonal || space) ? Colors.transparent : (dark ? const Color(0xFF0E0B1F) : const Color(0xFFF6F4FF)),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: dark ? Colors.white : ink,
        titleTextStyle: TextStyle(fontFamily: 'AppFont', fontSize: 20, fontWeight: FontWeight.w900, color: dark ? Colors.white : ink),
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      textTheme: base.textTheme.apply(bodyColor: dark ? Colors.white : ink, displayColor: dark ? Colors.white : ink, fontFamily: 'AppFont'),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: autumn ? const Color(0xF2FFF8EC) : (winter ? const Color(0xF5FBFDFF) : (space ? Space.glassStrong : (dark ? const Color(0xFF1C1836) : Colors.white))),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: (autumn ? Autumn.ochre : (winter ? Winter.glacier : kBrand)).withAlpha(seasonal ? 90 : 35))),
        focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: brand, width: 2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w800, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
          side: BorderSide(color: brand.withAlpha(90), width: 1.5),
          textStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w700),
        ),
      ),
      dialogTheme: autumn ? const DialogThemeData(backgroundColor: Autumn.paper) : (winter ? const DialogThemeData(backgroundColor: Winter.snow) : (space ? const DialogThemeData(backgroundColor: Space.glassStrong) : null)),
      bottomSheetTheme: autumn ? const BottomSheetThemeData(backgroundColor: Autumn.paper) : (winter ? const BottomSheetThemeData(backgroundColor: Winter.snow) : (space ? const BottomSheetThemeData(backgroundColor: Space.glassStrong) : null)),
      snackBarTheme: autumn
          ? const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: Autumn.ink, contentTextStyle: TextStyle(fontFamily: 'AppFont', color: Autumn.paper))
          : winter
              ? const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: Winter.night, contentTextStyle: TextStyle(fontFamily: 'AppFont', color: Winter.snow))
              : const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: Store.theme,
      builder: (context, look, _) => MaterialApp(
        title: 'Shavix',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa'),
        supportedLocales: const [Locale('fa'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // v4.2: themes switch instantly (no 200 ms ThemeData interpolation)
        themeAnimationDuration: Duration.zero,
        theme: _theme(Brightness.light, autumn: look == 'autumn', winter: look == 'winter'),
        darkTheme: _theme(Brightness.dark, space: look == 'space'),
        themeMode: (look == 'dark' || look == 'space') ? ThemeMode.dark : ThemeMode.light,
        scrollBehavior: const _AppScrollBehavior(),
        builder: (context, child) => look == 'space'
            ? SpaceBackdrop(child: child ?? const SizedBox.shrink())
            : look == 'autumn'
            ? AutumnBackdrop(child: child ?? const SizedBox.shrink())
            : (look == 'winter' ? WinterBackdrop(child: child ?? const SizedBox.shrink()) : (child ?? const SizedBox.shrink())),
        home: const Root(),
      ),
    );
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  @override
  Widget build(BuildContext context) {
    // v5.0: account gate first (email sign-in / sign-up / teacher / guest)
    return ValueListenableBuilder<int>(
      valueListenable: Cloud.state,
      builder: (context, _, __) {
        final needAuth = Cloud.ready && !Cloud.signedIn && !Cloud.skipped;
        final onboarded = Store.onboarded;
        final String key = needAuth ? 'auth' : (onboarded ? 'shell' : 'onboarding');
        final Widget child = needAuth
            ? AuthPage(gate: true, onDone: () => setState(() {}))
            : (onboarded ? const Shell() : Onboarding(onDone: () => setState(() {})));
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(key: ValueKey(key), child: child),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;

  /// v4.2: tabs are built on first visit (and pre-built one by one when the
  /// app is idle) instead of all six at start-up; hidden tabs get
  /// TickerMode(false) so their animations stop.
  final Set<int> _built = {0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.delayed(const Duration(seconds: 3), () => ClassSync.studentSync());
    _prebuild();
  }

  Future<void> _prebuild() async {
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    for (final i in const [1, 3, 5, 2, 4]) {
      if (!mounted) return;
      if (!_built.contains(i)) setState(() => _built.add(i));
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
  }

  void _go(int i) {
    if (i == tab) return;
    setState(() {
      tab = i;
      _built.add(i);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && DateTime.now().millisecondsSinceEpoch - Store.lastSync > 10 * 60000) {
      ClassSync.studentSync();
    }
  }

  Widget _page(int i) {
    switch (i) {
      case 0:
        return ValueListenableBuilder<bool>(
          valueListenable: Store.galaxyView,
          builder: (context, galaxy, _) => galaxy ? KahkeshanHome(goTab: _go) : HomePage(goTab: _go),
        );
      case 1:
        return const VocabHome();
      case 2:
        return const SeriesHub();
      case 3:
        return const SkillsPage();
      case 4:
        return const ClassLobby();
    }
    return const ProfilePage();
  }

  Widget _stack() => IndexedStack(index: tab, children: [
        for (var i = 0; i < ShavixNavBar.items.length; i++)
          TickerMode(
            enabled: i == tab,
            child: _built.contains(i) ? _page(i) : const SizedBox.shrink(),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      if (cons.maxWidth >= 900) {
        // Windows / tablet layout: side rail + centred content column.
        return Scaffold(
          body: SafeArea(
            child: Row(children: [
              const SizedBox(width: 12),
              ShavixSideRail(index: tab, onTap: _go),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: Store.galaxyView,
                  builder: (context, galaxy, child) => Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      // the galaxy uses the whole window
                      constraints: BoxConstraints(maxWidth: galaxy && tab == 0 ? double.infinity : 1080),
                      child: child,
                    ),
                  ),
                  child: _stack(),
                ),
              ),
            ]),
          ),
        );
      }
      return Scaffold(
        extendBody: true,
        body: _stack(),
        bottomNavigationBar: ShavixNavBar(index: tab, onTap: _go),
      );
    });
  }
}

/// Mouse / trackpad drag scrolling on Windows, like a touch screen.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };
}

/// Desktop / tablet side navigation (used when the window is wide).
class ShavixSideRail extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const ShavixSideRail({super.key, required this.index, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Container(
      width: 104,
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cardColor(context),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [BoxShadow(color: (isAutumn(context) ? Autumn.bark : (isWinter(context) ? Winter.night : kBrand)).withAlpha(40), blurRadius: 26, offset: const Offset(0, 10))],
      ),
      child: Column(children: [
        if (isWinter(context)) const SnowCap(height: 12),
        const SizedBox(height: 18),
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(gradient: LinearGradient(colors: themed(context, kAurora)), borderRadius: BorderRadius.circular(18)),
          child: const Center(child: Text('S', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))),
        ),
        const SizedBox(height: 6),
        Text('Shavix', style: TextStyle(fontWeight: FontWeight.w900, color: dark ? Colors.white : (isAutumn(context) ? Autumn.ink : (isWinter(context) ? Winter.ink : kInk)))),
        const SizedBox(height: 18),
        for (var i = 0; i < ShavixNavBar.items.length; i++)
          ListenableBuilder(
            listenable: ShavixNavBar.badges,
            builder: (context, _) {
              final sel = i == index;
              final badge = i == 4 ? Store.pendingCount + Groups.badge : 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onTap(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    width: 84,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      gradient: sel ? LinearGradient(colors: themed(context, kAurora)) : null,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(children: [
                      Badge(
                        isLabelVisible: badge > 0,
                        label: Text('$badge'),
                        child: Icon(ShavixNavBar.items[i][0] as IconData, color: sel ? Colors.white : softText(context)),
                      ),
                      const SizedBox(height: 4),
                      Text(ShavixNavBar.items[i][1] as String,
                          style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.w900 : FontWeight.w500, color: sel ? Colors.white : softText(context))),
                    ]),
                  ),
                ),
              );
            },
          ),
        const Spacer(),
        IconButton(
          tooltip: 'تغییر تم: کهکشان ← زمستان ← پاییز ← روشن ← تیره',
          onPressed: () {
            const order = ['space', 'winter', 'autumn', 'light', 'dark'];
            Store.setTheme(order[(order.indexOf(Store.theme.value) + 1) % order.length]);
          },
          icon: isWinter(context)
              ? const SnowflakeIcon(size: 24, color: Winter.sky)
              : isAutumn(context)
                  ? const LeafIcon(size: 24)
                  : Icon(dark ? Icons.ac_unit_rounded : Icons.dark_mode_rounded, color: softText(context)),
        ),
        const SizedBox(height: 12),
      ]),
    );
  }
}

/// Floating glass-like navigation bar with an animated gradient pill.
class ShavixNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const ShavixNavBar({super.key, required this.index, required this.onTap});

  /// Badge sources (assignments + classes): one merged listenable.
  static final Listenable badges = Listenable.merge([Store.tick, Groups.classes, Groups.requests]);

  static const items = <List<dynamic>>[
    [Icons.home_rounded, 'خانه'],
    [Icons.style_rounded, 'واژگان'],
    [Icons.movie_filter_rounded, 'سینما'],
    [Icons.extension_rounded, 'مهارت‌ها'],
    [Icons.video_call_rounded, 'کلاس'],
    [Icons.person_rounded, 'من'],
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        height: 68,
        decoration: BoxDecoration(
          color: isAutumn(context) ? const Color(0xF7FFF8EC) : (isWinter(context) ? const Color(0xF7FBFDFF) : (isDark(context) ? const Color(0xFF1C1836) : Colors.white)),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: (isAutumn(context) ? Autumn.bark : (isWinter(context) ? Winter.night : kBrand)).withAlpha(45), blurRadius: 26, offset: const Offset(0, 10))],
        ),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i),
                child: ListenableBuilder(
                  listenable: badges,
                  builder: (context, _) {
                    final sel = i == index;
                    final badge = i == 4 ? Store.pendingCount + Groups.badge : 0;
                    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.symmetric(horizontal: sel ? 12 : 6, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: sel ? LinearGradient(colors: themed(context, kAurora)) : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(items[i][0] as IconData, color: sel ? Colors.white : softText(context), size: 24),
                        ),
                        if (badge > 0)
                          Positioned(
                            top: -4,
                            right: -2,
                            child: CircleAvatar(radius: 9, backgroundColor: kBad, child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10))),
                          ),
                      ]),
                      const SizedBox(height: 3),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          fontFamily: 'AppFont',
                          fontSize: 11,
                          fontWeight: sel ? FontWeight.w900 : FontWeight.w500,
                          color: sel ? themedColor(context, kBrand) : softText(context),
                        ),
                        child: Text(items[i][1] as String),
                      ),
                    ]);
                  },
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
