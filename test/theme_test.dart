import 'package:blobnot/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ShellStyle shellOf(String styleId, {bool dark = false}) => buildTheme(
  styleId: styleId,
  accentIndex: 0,
  dark: dark,
).extension<ShellStyle>()!;

void main() {
  contrastTests();

  test('every style has a unique id and a label', () {
    final ids = kThemeStyles.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(kThemeStyles.every((s) => s.label.isNotEmpty), isTrue);
    expect(ids, contains('lite2'));
    expect(ids, contains('graphite'));
  });

  test(
    'Graphite is grey in both modes — neither near-white nor near-black',
    () {
      for (final dark in [false, true]) {
        final theme = buildTheme(
          styleId: 'graphite',
          accentIndex: 0,
          dark: dark,
        );
        for (final c in [
          theme.scaffoldBackgroundColor,
          theme.colorScheme.surface,
        ]) {
          final l = c.computeLuminance();
          expect(l, greaterThan(0.03), reason: '$c too close to black');
          expect(l, lessThan(0.7), reason: '$c too close to white');
          // Grey: the channels stay within a few steps of each other.
          final channels = [c.r, c.g, c.b];
          final spread =
              channels.reduce((a, b) => a > b ? a : b) -
              channels.reduce((a, b) => a < b ? a : b);
          expect(spread, lessThan(0.06), reason: '$c is not neutral');
        }
      }
      // Keeps the accent the user picked.
      expect(
        buildTheme(
          styleId: 'graphite',
          accentIndex: 4,
          dark: false,
        ).colorScheme.primary,
        kAccents[4],
      );
    },
  );

  test('an unknown style id falls back instead of throwing', () {
    expect(styleById('no-such-style').id, kThemeStyles.first.id);
  });

  group('Lite 2', () {
    test('keeps Ubuntu orange whatever accent is picked', () {
      for (final index in [0, 3, 7]) {
        final theme = buildTheme(
          styleId: 'lite2',
          accentIndex: index,
          dark: false,
        );
        expect(theme.colorScheme.primary, kUbuntuOrange);
      }
    });

    test('is flat and quiet, with small icons and a tight radius', () {
      final shell = shellOf('lite2');
      expect(shell.flat, isTrue);
      expect(shell.reducedMotion, isTrue);
      expect(shell.compactIcons, isTrue);
      expect(shell.radius, 6);
      expect(shell.borderColor, isNotNull);
      expect(shell.icon(22), 18);
      // Unlike Lite, it is not a newspaper — no serif headings.
      expect(shell.serifTitles, isFalse);
    });

    test('paints a different ground in light and dark', () {
      final light = buildTheme(styleId: 'lite2', accentIndex: 0, dark: false);
      final dark = buildTheme(styleId: 'lite2', accentIndex: 0, dark: true);
      expect(
        light.scaffoldBackgroundColor,
        isNot(dark.scaffoldBackgroundColor),
      );
      expect(light.colorScheme.surface, isNot(dark.colorScheme.surface));
      expect(dark.brightness, Brightness.dark);
    });
  });

  test('the other styles keep full-size icons and the chosen accent', () {
    for (final style in kThemeStyles.where((s) => s.id != 'lite2')) {
      final shell = shellOf(style.id);
      expect(shell.compactIcons, isFalse, reason: style.id);
      expect(shell.icon(22), 22, reason: style.id);
    }
    final petrol = buildTheme(styleId: 'petrol', accentIndex: 3, dark: false);
    expect(petrol.colorScheme.primary, kAccents[3]);
    // Lite stays monochrome.
    final lite = buildTheme(styleId: 'lite', accentIndex: 3, dark: false);
    expect(lite.colorScheme.primary, isNot(kAccents[3]));
    expect(lite.extension<ShellStyle>()!.serifTitles, isTrue);
  });

  test('White Blue: white panels, fixed blue, outlined cards', () {
    for (final index in [0, 2, 6]) {
      final theme = buildTheme(
        styleId: 'whiteblue',
        accentIndex: index,
        dark: false,
      );
      expect(theme.colorScheme.primary, kWhiteBlueAccent);
      expect(theme.colorScheme.surface, Colors.white);
    }
    final light = buildTheme(styleId: 'whiteblue', accentIndex: 0, dark: false);
    // A light page with a blue cast.
    final page = light.scaffoldBackgroundColor;
    expect(page.computeLuminance(), greaterThan(0.85));
    expect(page.b, greaterThan(page.r));
    final shell = light.extension<ShellStyle>()!;
    expect(shell.flat, isFalse);
    expect(shell.borderColor, isNotNull);
    expect(onAccent(kWhiteBlueAccent), Colors.white);
    final dark = buildTheme(styleId: 'whiteblue', accentIndex: 0, dark: true);
    expect(dark.brightness, Brightness.dark);
  });

  test('onAccent keeps label text readable on either accent', () {
    expect(onAccent(const Color(0xFF171717)), Colors.white);
    expect(onAccent(const Color(0xFFF5F5F5)), isNot(Colors.white));
    expect(onAccent(kUbuntuOrange), Colors.white);
  });
}

void contrastTests() {
  double ratio(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
  }

  test('redesigned styles reach 4.5:1 for text and accent', () {
    for (final style in kThemeStyles.where((s) => s.lightPane != null)) {
      for (final dark in [false, true]) {
        final theme = buildTheme(styleId: style.id, accentIndex: 0, dark: dark);
        final shell = theme.extension<ShellStyle>()!;
        final backgrounds = [
          theme.scaffoldBackgroundColor,
          theme.colorScheme.surface,
          shell.paneColor!,
          shell.listColor!,
          shell.activeColor!,
        ];
        for (final bg in backgrounds) {
          for (final (name, fg) in [
            ('text', theme.colorScheme.onSurface),
            ('muted', shell.muted!),
            ('accent', theme.colorScheme.primary),
          ]) {
            expect(
              ratio(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '${style.id} dark=$dark $name $fg on $bg',
            );
          }
        }
      }
    }
  });

  test('Hot tasks text is readable on every style, on its wash too', () {
    for (final style in kThemeStyles) {
      for (final dark in [false, true]) {
        final theme = buildTheme(styleId: style.id, accentIndex: 0, dark: dark);
        final shell = theme.extension<ShellStyle>()!;
        for (final ground in [
          theme.colorScheme.surface,
          shell.paneColor ?? theme.colorScheme.surface,
        ]) {
          for (final bg in [
            ground,
            Color.alphaBlend(hotWash(theme), ground),
            Color.alphaBlend(hotWash(theme, active: true), ground),
          ]) {
            expect(
              ratio(hotInk(theme), bg),
              greaterThanOrEqualTo(4.5),
              reason: '${style.id} dark=$dark on $bg',
            );
          }
        }
      }
    }
    expect(ratio(Colors.white, kHotDeep), greaterThanOrEqualTo(4.5));
  });

  test('no style falls back on the lilac surfaces of Material', () {
    for (final dark in [false, true]) {
      final base = dark
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true);
      List<Color> surfaces(ThemeData t) => [
        t.canvasColor,
        t.cardColor,
        t.colorScheme.surfaceContainerLow,
        t.colorScheme.surfaceContainer,
        t.colorScheme.surfaceContainerHigh,
        t.colorScheme.surfaceContainerHighest,
      ];
      final lilac = surfaces(base).toSet();
      for (final style in kThemeStyles) {
        final theme = buildTheme(styleId: style.id, accentIndex: 0, dark: dark);
        expect(
          surfaces(theme).where(lilac.contains),
          isEmpty,
          reason: '${style.id} dark=$dark',
        );
      }
    }
  });

  test('filled buttons stay readable in the redesigned styles', () {
    for (final style in kThemeStyles.where((s) => s.lightPane != null)) {
      for (final dark in [false, true]) {
        final c = buildTheme(
          styleId: style.id,
          accentIndex: 0,
          dark: dark,
        ).colorScheme;
        expect(
          ratio(c.onPrimary, c.primary),
          greaterThanOrEqualTo(4.5),
          reason: '${style.id} dark=$dark',
        );
      }
    }
  });

  test('Deep Navy stays dark in light mode', () {
    final theme = buildTheme(styleId: 'deepnavy', accentIndex: 0, dark: false);
    expect(theme.brightness, Brightness.dark);
  });
}
