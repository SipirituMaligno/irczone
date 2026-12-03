import 'package:flutter/material.dart';

/// One colour scheme. IRCzone colours: navy, blue, white and greys from the logo.
class Palette {
  final String id;
  final String name;
  final Brightness brightness;
  final Color navy; // top bar
  final Color accent; // bright blue from the logo stripe
  final Color brandLight; // readable tint of the same blue
  final Color bg;
  final Color panel;
  final Color drawer;
  final Color text;
  final Color muted;
  final Color badge;
  final Color mentionTint;
  final Color red; // errors only
  final Color notice;
  final List<Color> nicks;

  const Palette({
    required this.id,
    required this.name,
    required this.brightness,
    required this.navy,
    required this.accent,
    required this.brandLight,
    required this.bg,
    required this.panel,
    required this.drawer,
    required this.text,
    required this.muted,
    required this.badge,
    required this.mentionTint,
    required this.red,
    required this.notice,
    required this.nicks,
  });
}

const _darkNicks = [
  Color(0xFFFFFFFF),
  Color(0xFF6C6CFF),
  Color(0xFF9FA8FF),
  Color(0xFFC5CAFF),
  Color(0xFFB0B0B0),
  Color(0xFF8AB4FF),
  Color(0xFFD9D9D9),
  Color(0xFF5C7CFF),
];


const palettes = <Palette>[
  Palette(
    id: 'dark',
    name: 'IRCzone Dark',
    brightness: Brightness.dark,
    navy: Color(0xFF020181),
    accent: Color(0xFF1414FF),
    brandLight: Color(0xFF6C6CFF),
    bg: Color(0xFF161616),
    panel: Color(0xFF1E1E1E),
    drawer: Color(0xFF1B1B1B),
    text: Color(0xFFEDEDED),
    muted: Color(0xFF9E9E9E),
    badge: Color(0xFF555555),
    mentionTint: Color(0x336C6CFF),
    red: Color(0xFFFF5252),
    notice: Color(0xFFB9B9FF),
    nicks: _darkNicks,
  ),
  Palette(
    id: 'midnight',
    name: 'Midnight (pure black)',
    brightness: Brightness.dark,
    navy: Color(0xFF000033),
    accent: Color(0xFF1414FF),
    brandLight: Color(0xFF7C7CFF),
    bg: Color(0xFF000000),
    panel: Color(0xFF0D0D0D),
    drawer: Color(0xFF080808),
    text: Color(0xFFE6E6E6),
    muted: Color(0xFF8A8A8A),
    badge: Color(0xFF444444),
    mentionTint: Color(0x337C7CFF),
    red: Color(0xFFFF5252),
    notice: Color(0xFFB9B9FF),
    nicks: _darkNicks,
  ),
  Palette(
    id: 'navy',
    name: 'Deep Navy',
    brightness: Brightness.dark,
    navy: Color(0xFF020181),
    accent: Color(0xFF3B3BFF),
    brandLight: Color(0xFF8C8CFF),
    bg: Color(0xFF0B0B2E),
    panel: Color(0xFF14143D),
    drawer: Color(0xFF101036),
    text: Color(0xFFEDEDFF),
    muted: Color(0xFF9A9AC4),
    badge: Color(0xFF3A3A6A),
    mentionTint: Color(0x338C8CFF),
    red: Color(0xFFFF6B6B),
    notice: Color(0xFFC4C4FF),
    nicks: _darkNicks,
  ),
];

Palette paletteById(String id) =>
    palettes.firstWhere((p) => p.id == id, orElse: () => palettes.first);

/// Appearance settings. Read while building; AppState changes them and rebuilds
/// the whole app.
class Ui {
  static Palette p = palettes.first;
  static double fontSize = 15;
  static bool mono = false;
  static bool timestamps = true;

  /// Modern layout: show the time before the nick instead of after it.
  static bool timeBeforeNick = false;
  static bool showJoinsParts = true;

  static String? get fontFamily => mono ? 'monospace' : null;

  /// Light theme: slightly heavier text so it reads well on white.
  static FontWeight? get weight =>
      p.brightness == Brightness.light ? FontWeight.w500 : null;
}

/// Colour names used across the app. They follow the chosen theme.
class AppColors {
  static Color get navy => Ui.p.navy;
  static Color get accent => Ui.p.accent;
  static Color get brandLight => Ui.p.brandLight;
  static Color get bg => Ui.p.bg;
  static Color get panel => Ui.p.panel;
  static Color get drawer => Ui.p.drawer;
  static Color get text => Ui.p.text;
  static Color get muted => Ui.p.muted;
  static Color get badge => Ui.p.badge;
  static Color get mentionTint => Ui.p.mentionTint;
  static Color get red => Ui.p.red;
  static Color get notice => Ui.p.notice;
  static Color get link => Ui.p.brandLight;
  static Color get opMark =>
      Ui.p.brightness == Brightness.dark ? Colors.white : Ui.p.navy;
}

/// The same nick always gets the same colour.
Color nickColor(String nick) {
  var h = 0;
  for (final c in nick.toLowerCase().codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  final list = Ui.p.nicks;
  return list[h % list.length];
}

ThemeData buildTheme() {
  final p = Ui.p;
  final scheme = ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: p.brightness,
  ).copyWith(
    surface: p.bg,
    onSurface: p.text,
    primary: p.accent,
    error: p.red,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    appBarTheme: AppBarTheme(
      backgroundColor: p.navy,
      foregroundColor: Colors.white,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: p.drawer),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.panel),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.panel,
      border: const OutlineInputBorder(),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbVisibility: WidgetStateProperty.all(true),
      thickness: WidgetStateProperty.all(6),
    ),
  );
}
