import 'package:flutter/material.dart';

import 'tabler_icons.dart';

/// Accent palette — index stored in vault settings.json.
const List<Color> kAccents = [
  Color(0xFF4FD1E0), // petrol cyan (default)
  Color(0xFF7DD87D), // green
  Color(0xFFE0A34F), // amber
  Color(0xFFE07D9A), // rose
  Color(0xFF9A7DE0), // violet
  Color(0xFF4F9AE0), // blue
  Color(0xFFE0D24F), // yellow
  Color(0xFFE07A3F), // warm orange (Sand theme)
];

/// Background style with a dark and a light variant (original Settings had
/// Theme = System/Light/Dark plus Theme style = Petrol/Honey/Sky/Sage).
class ThemeStyle {
  const ThemeStyle({
    required this.id,
    required this.label,
    required this.darkScaffold,
    required this.darkSurface,
    required this.lightScaffold,
    required this.lightSurface,
    this.flat = false,
    this.compact = false,
    this.fixedAccent,
    this.lightBorder,
    this.darkBorder,
    this.tintContainers = false,
    this.lightInk,
    this.lightMuted,
    this.lightPane,
    this.lightList,
    this.lightActive,
    this.darkInk,
    this.darkMuted,
    this.darkPane,
    this.darkList,
    this.darkActive,
    this.darkAccent,
    this.alwaysDark = false,
  });

  /// A style of the redesign: white cards, its own page, folders-column and
  /// list colours. In dark mode it takes the Deep Navy colours.
  const ThemeStyle.modern({
    required this.id,
    required this.label,
    required Color page,
    required Color pane,
    required Color list,
    required Color accent,
    required Color active,
    required Color border,
    required Color ink,
    required Color muted,
    Color surface = const Color(0xFFFFFFFF),
    this.alwaysDark = false,
  }) : darkScaffold = const Color(0xFF101D31),
       darkSurface = const Color(0xFF1B304D),
       lightScaffold = page,
       lightSurface = surface,
       flat = false,
       compact = false,
       fixedAccent = accent,
       lightBorder = border,
       darkBorder = const Color(0xFF30445E),
       tintContainers = true,
       lightInk = ink,
       lightMuted = muted,
       lightPane = pane,
       lightList = list,
       lightActive = active,
       darkInk = const Color(0xFFE8F0FA),
       darkMuted = const Color(0xFFA6B7CB),
       darkPane = const Color(0xFF142640),
       darkList = const Color(0xFF17294A),
       darkActive = const Color(0xFF243F63),
       darkAccent = kDarkAccent;

  /// Accent in dark mode, when it differs from [fixedAccent].
  final Color? darkAccent;

  /// Dark whatever the theme mode says ("Deep Navy").
  final bool alwaysDark;

  final String id;
  final String label;
  final Color darkScaffold;
  final Color darkSurface;
  final Color lightScaffold;
  final Color lightSurface;

  /// Minimal/lightweight rendering: flat cards (no shadow, no radius, no
  /// blur) instead of the floating v2.0 shell look — cheaper to paint and
  /// visually the plainest option (used by the "Lite" style).
  final bool flat;

  /// Desktop-suite look ("Lite 2"): small icons, tight radius, hairline
  /// borders and hardly any animation, with a fixed accent instead of the
  /// chosen one.
  final bool compact;

  /// Accent this style always uses, ignoring the accent picker.
  final Color? fixedAccent;

  /// A thin card outline drawn along with the shadow ("White Blue").
  final Color? lightBorder;
  final Color? darkBorder;

  /// Selected buttons and chips in a see-through wash of the accent instead
  /// of Material's own lilac container colours.
  final bool tintContainers;

  /// The redesigned styles name their text colours, the colours of the
  /// folders column and the notes list, and the wash behind the active item.
  /// Null leaves Material's own.
  final Color? lightInk, lightMuted, lightPane, lightList, lightActive;
  final Color? darkInk, darkMuted, darkPane, darkList, darkActive;
}

const List<ThemeStyle> kThemeStyles = [
  // The redesigned styles come first; Lite Blue is the default. Secondary
  // text and links were darkened from the first draft so they reach 4.5:1 on
  // every background of their style (checked by theme_test).
  ThemeStyle.modern(
    id: 'liteblue',
    label: 'Lite Blue',
    page: Color(0xFFEDF4FC),
    pane: Color(0xFFF4F8FD),
    list: Color(0xFFF8FAFD),
    accent: kLiteBlueAccent,
    active: Color(0xFFDCEBFA),
    border: Color(0xFFD5E1EF),
    ink: Color(0xFF172B46),
    muted: Color(0xFF5B697C),
  ),
  ThemeStyle.modern(
    id: 'classicblue',
    label: 'Classic Blue',
    page: Color(0xFFF1F4F8),
    pane: Color(0xFFE7EDF5),
    list: Color(0xFFF7F9FC),
    accent: Color(0xFF234E85),
    active: Color(0xFFCBD9EA),
    border: Color(0xFFD4DDE8),
    ink: Color(0xFF243247),
    muted: Color(0xFF525D6D),
  ),
  ThemeStyle.modern(
    id: 'freshgreen',
    label: 'Fresh Green',
    page: Color(0xFFF1F8F4),
    pane: Color(0xFFE8F3EC),
    list: Color(0xFFF6FBF8),
    accent: Color(0xFF077258),
    active: Color(0xFFC8EBDD),
    border: Color(0xFFD7E8DF),
    ink: Color(0xFF233A32),
    muted: Color(0xFF57675F),
  ),
  ThemeStyle.modern(
    id: 'warmgray',
    label: 'Warm Gray',
    page: Color(0xFFF2F2F0),
    pane: Color(0xFFEAEAE7),
    list: Color(0xFFF7F7F5),
    accent: Color(0xFF555B63),
    active: Color(0xFFE1E3E5),
    border: Color(0xFFD8DADD),
    ink: Color(0xFF282D34),
    muted: Color(0xFF5E636A),
  ),
  ThemeStyle.modern(
    id: 'deepnavy',
    label: 'Deep Navy',
    page: Color(0xFF101D31),
    pane: Color(0xFF142640),
    list: Color(0xFF17294A),
    surface: Color(0xFF1B304D),
    accent: kDarkAccent,
    active: Color(0xFF243F63),
    border: Color(0xFF30445E),
    ink: Color(0xFFE8F0FA),
    muted: Color(0xFFA6B7CB),
    alwaysDark: true,
  ),
  ThemeStyle.modern(
    id: 'lightviolet',
    label: 'Light Violet',
    page: Color(0xFFF6F2FC),
    pane: Color(0xFFF0EAF9),
    list: Color(0xFFFAF8FE),
    accent: Color(0xFF6C42BE),
    active: Color(0xFFDED2F5),
    border: Color(0xFFE2DAF0),
    ink: Color(0xFF302B40),
    muted: Color(0xFF5E596A),
  ),
  ThemeStyle(
    id: 'petrol',
    label: 'Petrol',
    darkScaffold: Color(0xFF1C2426),
    darkSurface: Color(0xFF232D30),
    lightScaffold: Color(0xFFF5F2EA),
    lightSurface: Color(0xFFFFFFFF),
  ),
  ThemeStyle(
    id: 'honey',
    label: 'Honey',
    darkScaffold: Color(0xFF2A2314),
    darkSurface: Color(0xFF342C1B),
    lightScaffold: Color(0xFFF6E7BF),
    lightSurface: Color(0xFFFCF3DA),
  ),
  ThemeStyle(
    id: 'sky',
    label: 'Sky',
    darkScaffold: Color(0xFF141A2E),
    darkSurface: Color(0xFF1D2440),
    lightScaffold: Color(0xFFF1F4F8),
    lightSurface: Color(0xFFFFFFFF),
  ),
  ThemeStyle(
    id: 'sage',
    label: 'Sage',
    darkScaffold: Color(0xFF1A241C),
    darkSurface: Color(0xFF223026),
    lightScaffold: Color(0xFFEDF4EC),
    lightSurface: Color(0xFFFFFFFF),
  ),
  // Warm "v2.0" look: cream page with near-white cards.
  ThemeStyle(
    id: 'sand',
    label: 'Sand',
    darkScaffold: Color(0xFF272016),
    darkSurface: Color(0xFF332A1D),
    lightScaffold: Color(0xFFF0E9DA),
    lightSurface: Color(0xFFFBF7EF),
  ),
  // "Newsprint": black-and-white newspaper / TXT-file look — no accent
  // colour at all (buildTheme ignores accentIndex for this style), flat
  // hairline-bordered cards instead of shadows, fewer animations. See
  // buildTheme() for the rest of the grayscale/rule palette.
  ThemeStyle(
    id: 'lite',
    label: 'Lite',
    darkScaffold: Color(0xFF161616),
    darkSurface: Color(0xFF1C1C1C),
    lightScaffold: Color(0xFFF1F1EF),
    lightSurface: Color(0xFFF8F8F7),
    flat: true,
  ),
  // "Graphite": grey in both modes — neither the near-white nor near-black
  // every other style uses, but a real mid grey, lighter or darker.
  ThemeStyle(
    id: 'graphite',
    label: 'Graphite',
    darkScaffold: Color(0xFF3B3E43),
    darkSurface: Color(0xFF474A50),
    lightScaffold: Color(0xFFB9BCC0),
    lightSurface: Color(0xFFC9CCD0),
  ),
  // "Lite 2": the calm grey-and-orange of a Ubuntu desktop window. Keeps
  // colour (unlike Lite) but shrinks every control except the Hot tasks
  // flame, squares off the cards and drops the decorative motion.
  ThemeStyle(
    id: 'lite2',
    label: 'Lite 2',
    darkScaffold: Color(0xFF1D1B1A),
    darkSurface: Color(0xFF282626),
    lightScaffold: Color(0xFFF2F0EF),
    lightSurface: Color(0xFFFAFAFA),
    compact: true,
    fixedAccent: kUbuntuOrange,
  ),
  // "White Blue": a messenger-style window — white panels on a barely blue
  // page, with active items in a see-through light blue.
  ThemeStyle(
    id: 'whiteblue',
    label: 'White Blue',
    darkScaffold: Color(0xFF111827),
    darkSurface: Color(0xFF1A2335),
    lightScaffold: Color(0xFFEFF4FB),
    lightSurface: Color(0xFFFFFFFF),
    fixedAccent: kWhiteBlueAccent,
    lightBorder: Color(0xFFDCE7F5),
    darkBorder: Color(0xFF26324A),
    tintContainers: true,
  ),
];

/// The blue of the "Lite Blue" style.
const Color kLiteBlueAccent = Color(0xFF1665CB);

/// The redesigned styles' accent on dark.
const Color kDarkAccent = Color(0xFF79B3F6);

/// The blue of the "White Blue" style.
const Color kWhiteBlueAccent = Color(0xFF3B82F6);

/// Ubuntu's signature orange, the accent of the "Lite 2" style.
const Color kUbuntuOrange = Color(0xFFE95420);

ThemeStyle styleById(String id) => kThemeStyles.firstWhere(
  (s) => s.id == id,
  orElse: () => kThemeStyles.first,
);

/// Readable text colour for content painted directly on [accent] — needed
/// because "Lite" makes accent literal ink/paper (near-black or near-white
/// depending on brightness), so a hardcoded white label would vanish on the
/// dark-mode ink square. Plain luminance check; fine for every other style
/// too since their accents are all mid-saturation.
Color onAccent(Color accent) =>
    accent.computeLuminance() > 0.5 ? const Color(0xFF171717) : Colors.white;

/// Fixed sage-green used for project tags and the activity heatmap, so those
/// read as green regardless of the chosen accent (matches the v2.0 look).
const Color kTagGreen = Color(0xFF6E9E52);

/// The flame of the Hot tasks view — same warm orange as the Sand accent.
const Color kHotColor = Color(0xFFE07A3F);

/// The fill under white digits: [kHotColor] is too light to carry small text.
const Color kHotDeep = Color(0xFFB4531A);

/// Hot tasks written out, readable on the theme's own ground.
Color hotInk(ThemeData theme) {
  final ground = theme.colorScheme.surface.computeLuminance();
  if (ground > 0.75) return const Color(0xFF963F0A); // white and near-white
  if (ground > 0.25) return const Color(0xFF6E2D05); // the grey of Graphite
  if (ground > 0.05) return const Color(0xFFFFCCAA); // dark grey
  return const Color(0xFFFFB084);
}

/// The warm ground that marks Hot tasks wherever they are listed.
Color hotWash(ThemeData theme, {bool active = false}) => kHotColor.withValues(
  alpha:
      (theme.brightness == Brightness.dark ? 0.16 : 0.14) +
      (active ? (theme.brightness == Brightness.dark ? 0.08 : 0.12) : 0),
);

/// Rounded-card shell metrics shared across the redesigned surfaces.
const double kCardRadius = 18;
const double kShellGap = 12;

/// Below this width the desktop card shell (rail + sidebar + editor + graph
/// side-by-side) has no room to breathe — switch to a single-pane phone
/// layout instead (drawer for nav+notes, one full-screen body, bottom
/// toolbar in the editor).
const double kMobileBreakpoint = 700;

/// Soft drop shadow for the floating cards.
List<BoxShadow> cardShadow(bool dark) => [
  BoxShadow(
    color: Colors.black.withValues(alpha: dark ? 0.30 : 0.06),
    blurRadius: 16,
    offset: const Offset(0, 4),
  ),
];

/// Per-style shell metrics carried on [ThemeData] so [ShellCard] (and a
/// couple of other spots) can render the "Lite" style — flat, square,
/// hairline-bordered, quieter — without every call site needing to know
/// which style is active.
class ShellStyle extends ThemeExtension<ShellStyle> {
  const ShellStyle({
    required this.flat,
    required this.radius,
    this.borderColor,
    this.reducedMotion = false,
    this.serifTitles = false,
    this.compactIcons = false,
    this.paneColor,
    this.listColor,
    this.activeColor,
    this.muted,
  });

  /// Folders column, notes list, active-item wash and secondary text of the
  /// redesigned styles; null in the others.
  final Color? paneColor;
  final Color? listColor;
  final Color? activeColor;
  final Color? muted;

  final bool flat;
  final double radius;

  /// Hairline card border used instead of a shadow when [flat] is true.
  final Color? borderColor;

  /// Skips decorative-only animation (currently: the reminder glyph pulse) —
  /// used by the newspaper/TXT-file "Lite" style, which asked for as little
  /// motion as the medium it imitates.
  final bool reducedMotion;

  /// Renders the wordmark and note titles in a serif "masthead" face
  /// instead of the app's usual sans/mono — a Lite-only touch.
  final bool serifTitles;

  /// Shrinks the rail and toolbar icons ("Lite 2"). The Hot tasks flame
  /// keeps its size — it is the one control meant to stay prominent.
  final bool compactIcons;

  /// Size for a rail/toolbar icon under this style.
  double icon(double normal) => compactIcons ? normal - 4 : normal;

  @override
  ShellStyle copyWith({
    bool? flat,
    double? radius,
    Color? borderColor,
    bool? reducedMotion,
    bool? serifTitles,
    bool? compactIcons,
    Color? paneColor,
    Color? listColor,
    Color? activeColor,
    Color? muted,
  }) => ShellStyle(
    flat: flat ?? this.flat,
    radius: radius ?? this.radius,
    borderColor: borderColor ?? this.borderColor,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    serifTitles: serifTitles ?? this.serifTitles,
    compactIcons: compactIcons ?? this.compactIcons,
    paneColor: paneColor ?? this.paneColor,
    listColor: listColor ?? this.listColor,
    activeColor: activeColor ?? this.activeColor,
    muted: muted ?? this.muted,
  );

  @override
  ShellStyle lerp(ThemeExtension<ShellStyle>? other, double t) =>
      other is ShellStyle && t >= 0.5 ? other : this;
}

/// System serif fallback stack used for Lite's "masthead" headings — no new
/// font asset, so the lightweight style stays lightweight.
const List<String> kMastheadFontFallback = ['Georgia', 'Times New Roman'];

ThemeMode themeModeOf(String mode) => switch (mode) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

final _built = <(String, int, bool), ThemeData>{};

/// The theme for one choice of style, accent and brightness. Made once: the
/// same object tells the framework that nothing under it has to be redrawn.
ThemeData buildTheme({
  required String styleId,
  required int accentIndex,
  required bool dark,
}) => _built[(styleId, accentIndex, dark)] ??= _buildTheme(
  styleId: styleId,
  accentIndex: accentIndex,
  dark: dark,
);

ThemeData _buildTheme({
  required String styleId,
  required int accentIndex,
  required bool dark,
}) {
  final style = styleById(styleId);
  dark = dark || style.alwaysDark;
  final base = dark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);
  final scaffold = dark ? style.darkScaffold : style.lightScaffold;
  final surface = dark ? style.darkSurface : style.lightSurface;

  // "Lite" is deliberately monochrome — a newspaper/TXT-file look, so the
  // chosen accent colour is ignored on purpose and "primary" becomes plain
  // ink instead. Selection/active states invert ink↔paper rather than tint.
  final rule = dark ? const Color(0xFF333331) : const Color(0xFFC9C9C6);
  final ink = dark ? const Color(0xFFE9E9E6) : const Color(0xFF171717);
  final accent = style.flat
      ? ink
      : dark && style.darkAccent != null
      ? style.darkAccent!
      : style.fixedAccent ??
            kAccents[accentIndex.clamp(0, kAccents.length - 1)];
  final text = dark ? style.darkInk : style.lightInk;
  final muted = dark ? style.darkMuted : style.lightMuted;
  final active = dark ? style.darkActive : style.lightActive;
  // Lite 2 borrows Ubuntu's window separator greys rather than Lite's rules.
  final hairline = style.compact
      ? (dark ? const Color(0xFF3A3736) : const Color(0xFFD6D2CF))
      : rule;
  final plain = style.flat || style.compact;
  // Material's own greys lean lilac. Every surface it picks by itself — menus,
  // the drawer, chips, code — comes from the style instead.
  Color shade(double strength) => Color.alphaBlend(
    (dark ? Colors.white : Colors.black).withValues(alpha: strength),
    surface,
  );
  final pane = dark ? style.darkPane : style.lightPane;
  final list = dark ? style.darkList : style.lightList;
  final border = dark ? style.darkBorder : style.lightBorder;
  final wash =
      active ?? Color.alphaBlend(accent.withValues(alpha: 0.16), surface);

  return base.copyWith(
    scaffoldBackgroundColor: scaffold,
    // Back, close and menu buttons Flutter draws itself.
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(TablerIcons.arrowLeft),
      closeButtonIconBuilder: (_) => const Icon(TablerIcons.x),
      drawerButtonIconBuilder: (_) => const Icon(TablerIcons.menu2),
    ),
    colorScheme: base.colorScheme.copyWith(
      primary: accent,
      secondary: accent,
      // The text on a filled button of the redesigned styles.
      onPrimary: style.lightPane == null
          ? null
          : dark
          ? const Color(0xFF0E1B30)
          : Colors.white,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: muted,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: surface,
      surfaceContainerLow: list ?? shade(0.02),
      surfaceContainer: list ?? shade(0.04),
      surfaceContainerHigh: pane ?? shade(0.06),
      surfaceContainerHighest: active ?? shade(0.10),
      outlineVariant: border,
      outline: muted == null
          ? null
          : Color.alphaBlend(muted.withValues(alpha: 0.7), surface),
      primaryContainer: style.tintContainers ? wash : null,
      secondaryContainer: style.tintContainers ? wash : null,
      onPrimaryContainer: style.tintContainers ? accent : null,
      onSecondaryContainer: style.tintContainers ? accent : null,
    ),
    textTheme: text == null
        ? base.textTheme
        : base.textTheme.apply(bodyColor: text, displayColor: text),
    canvasColor: surface,
    // The ground of code in a note.
    cardColor: pane ?? shade(0.05),
    appBarTheme: base.appBarTheme.copyWith(backgroundColor: scaffold),
    // Material 3 tints menus and dialogs toward its own seed colour, which
    // fights every one of these palettes; use the style's own surface.
    // Menus and dialogs keep the corners of the rest of the window, not
    // Material's much rounder dialogs and nearly square menus.
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.flat ? 0 : 10),
      ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.flat ? 0 : 14),
      ),
    ),
    dividerColor: plain ? hairline : (dark ? Colors.white12 : Colors.black12),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionColor: accent.withValues(alpha: 0.3),
    ),
    // Lite 2 is meant to feel like a quiet desktop app: no page transitions
    // beyond a fade, and nothing that slides or bounces.
    pageTransitionsTheme: style.compact
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
            },
          )
        : base.pageTransitionsTheme,
    extensions: [
      ShellStyle(
        flat: plain,
        radius: style.flat ? 0 : (style.compact ? 6 : kCardRadius),
        borderColor: plain
            ? hairline
            : (dark ? style.darkBorder : style.lightBorder),
        reducedMotion: plain,
        serifTitles: style.flat,
        compactIcons: style.compact,
        paneColor: dark ? style.darkPane : style.lightPane,
        listColor: dark ? style.darkList : style.lightList,
        activeColor: active,
        muted: muted,
      ),
    ],
  );
}
