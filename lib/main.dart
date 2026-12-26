import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'l10n/tr.dart';
import 'state/external_files_controller.dart';
import 'services/settings_store.dart' show VaultSettings;
import 'services/window_fit.dart';
import 'state/vault_controller.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

/// App version string surfaced in the About dialog. Keep in sync with pubspec.
const String kAppVersion = '2.21';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = VaultController();
  // Start reading the vault right away: it overlaps with the window set-up
  // below instead of beginning only after the window is on screen.
  final boot = controller.bootstrap();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    // Needed for the Fullscreen toggle in the rail. No close-interception or
    // tray icon here on purpose — that used to cost several seconds of
    // native shutdown latency (measured) for a tray+system-toast feature
    // set that's no longer worth the cost.
    await windowManager.ensureInitialized();
    if (Platform.isWindows) {
      // Hide the plain black OS title bar (it didn't match the app's theme
      // or accent colour at all) and replace it with a themed one built in
      // _WindowsShell below.
      await windowManager.waitUntilReadyToShow(
        const WindowOptions(titleBarStyle: TitleBarStyle.hidden),
        () async {
          // Last session's size and place, fitted to today's screens (the
          // runner's fixed corner would sit under a taskbar docked on top).
          await restoreWindow();
          windowManager
            ..addListener(KeepTitleBarReachable())
            ..addListener(RememberWindow());
          // Give the notes a short head start so the window opens already
          // filled; a slow drive does not hold the window back for long.
          await boot.timeout(
            const Duration(milliseconds: 600),
            onTimeout: () {},
          );
          await windowManager.show();
          await windowManager.focus();
        },
      );
    }
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: controller),
        ChangeNotifierProvider(create: (_) => ExternalFilesController()),
      ],
      child: const BloBnotApp(),
    ),
  );
}

class BloBnotApp extends StatefulWidget {
  const BloBnotApp({super.key});

  @override
  State<BloBnotApp> createState() => _BloBnotAppState();
}

class _BloBnotAppState extends State<BloBnotApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => setState(() {});

  /// Texts come from [tr], which nothing on screen listens to: after a change
  /// of language every widget is drawn again, keeping its state.
  void _setLanguage(String setting) {
    final language = resolveLanguage(
      setting,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    if (language == appLanguage) return;
    appLanguage = language;
    void redraw(Element element) {
      element
        ..markNeedsBuild()
        ..visitChildren(redraw);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.visitChildElements(redraw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.select<VaultController, VaultSettings>((c) => c.settings);
    _setLanguage(s.language);
    return MaterialApp(
      title: 'BloBnot',
      debugShowCheckedModeBanner: false,
      locale: Locale(appLanguage),
      supportedLocales: const [Locale('en'), Locale('ru'), Locale('uk')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(
        styleId: s.themeStyle,
        accentIndex: s.accentIndex,
        dark: false,
      ),
      darkTheme: buildTheme(
        styleId: s.themeStyle,
        accentIndex: s.accentIndex,
        dark: true,
      ),
      themeMode: themeModeOf(s.themeMode),
      home: const WindowFrame(child: HomePage()),
    );
  }
}

/// On Windows, puts a title bar that matches the app's theme over a page
/// instead of the OS's plain black one (native chrome is hidden — see
/// `TitleBarStyle.hidden` in `main()`). A page that covers the window needs
/// its own, or the window cannot be moved or closed from it.
class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows) return child;
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          SizedBox(
            height: kWindowCaptionHeight,
            child: WindowCaption(
              brightness: theme.brightness,
              backgroundColor: theme.scaffoldBackgroundColor,
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'B',
                      style: TextStyle(
                        color: onAccent(theme.colorScheme.primary),
                        fontWeight: FontWeight.w800,
                        fontSize: 10,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'BloBnot',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
