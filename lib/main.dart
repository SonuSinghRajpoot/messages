import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_model.dart';
import 'engine.dart';
import 'screens/chat.dart';
import 'screens/home.dart';
import 'screens/lock.dart';
import 'screens/new_chat.dart';
import 'screens/onboarding.dart';
import 'theme/theme.dart';
import 'widgets/keyboard_resync.dart';

final navigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  perfMark('main()');
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Hold the first frame until settings arrive (about 1 ms), so it is drawn in the chosen theme
  // instead of flashing the system theme first.
  WidgetsBinding.instance.deferFirstFrame();
  final model = AppModel()..start(onReady: WidgetsBinding.instance.allowFirstFrame);
  runApp(AppScope(model: model, child: const MySmsApp()));
}

class MySmsApp extends StatefulWidget {
  const MySmsApp({super.key});

  @override
  State<MySmsApp> createState() => _MySmsAppState();
}

class _MySmsAppState extends State<MySmsApp> {
  StreamSubscription<Map<String, Object?>>? _nav;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () {
        final m = AppScope.read(context);
        m.refreshState();
        // Search sync after the inbox refresh, so they don't compete.
        m.refreshConversations().then((_) => Engine.call('syncSearch'));
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _nav ??= AppScope.read(context).navRequests.listen(_handleNav);
  }

  void _handleNav(Map<String, Object?> r) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    switch (r['route']) {
      case 'thread':
        nav.popUntil((route) => route.isFirst);
        nav.push(MaterialPageRoute(builder: (_) => ChatScreen(threadId: r['threadId'] as int)));
      case 'compose':
        nav.push(
          MaterialPageRoute(
            builder: (_) => ChatScreen(address: r['address'] as String, draft: r['body'] as String? ?? ''),
          ),
        );
      case 'newchat':
        nav.push(MaterialPageRoute(builder: (_) => NewChatScreen(draft: r['body'] as String? ?? '')));
      case 'bills':
        nav.popUntil((route) => route.isFirst);
        HomeScreen.selectTab(HomeTab.bills);
    }
  }

  @override
  void dispose() {
    _nav?.cancel();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    // Android's own colours when they come from the wallpaper; with Samsung's Colour palette off
    // they are a stock blue, so the palette is built from the wallpaper's main colour instead.
    ColorScheme? wallpaper(Brightness b, String mode) => !m.wallpaperColors
        ? null
        : m.paletteOff && m.wallpaperColor != null
        ? AppTheme.wallpaperScheme(b, seed: m.wallpaperColor, contrast: m.contrast)
        : AppTheme.wallpaperScheme(b, roles: m.systemColors(mode), seed: m.wallpaperSeed, contrast: m.contrast);
    return MaterialApp(
      title: 'Messages',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.light(wallpaper: wallpaper(Brightness.light, 'light'), contrast: m.contrast),
      darkTheme: AppTheme.dark(wallpaper: wallpaper(Brightness.dark, 'dark'), contrast: m.contrast),
      themeMode: switch (m.themeMode) {
        'LIGHT' => ThemeMode.light,
        'DARK' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final system = mq.textScaler.scale(1);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(system * m.fontScale)),
          // Theme background behind every page, so a transition never reveals Flutter's black surface.
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: KeyboardResync(child: LockGate(child: child!)),
          ),
        );
      },
      home: !m.loaded
          ? const Scaffold()
          : m.onboardingDone
          ? const HomeScreen()
          : const OnboardingScreen(),
    );
  }
}
