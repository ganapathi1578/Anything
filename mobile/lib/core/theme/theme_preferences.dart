import 'dart:convert';

import 'package:material_ui/material_ui.dart';

enum AppThemeChoice { system, light, dark, amoled }

enum AppDensity { compact, normal, comfortable }

class ThemePreferences {
  const ThemePreferences({
    this.mode = AppThemeChoice.system,
    this.accentColorHex = '#0F766E',
    this.density = AppDensity.normal,
    this.fontScale = 1.0,
    this.cardRadius = 14.0,
    this.preferGrid = false,
    this.languageCode = 'en',
    this.backendUrl = 'http://127.0.0.1:8000',
    this.aiMode = 'freellmapi',
    this.allowPaidSarvam = false,
  });

  final AppThemeChoice mode;
  final String accentColorHex;
  final AppDensity density;
  final double fontScale;
  final double cardRadius;
  final bool preferGrid;
  final String languageCode; // en | te | hi
  final String backendUrl;
  final String aiMode; // local | freellmapi | sarvam
  final bool allowPaidSarvam;

  Color get accentColor {
    final hex = accentColorHex.replaceFirst('#', '');
    final parsed = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
    return Color(parsed ?? 0xFF0F766E);
  }

  double get contentPadding => switch (density) {
    AppDensity.compact => 10,
    AppDensity.normal => 16,
    AppDensity.comfortable => 22,
  };

  double get itemSpacing => switch (density) {
    AppDensity.compact => 8,
    AppDensity.normal => 12,
    AppDensity.comfortable => 18,
  };

  ThemeMode get flutterThemeMode => switch (mode) {
    AppThemeChoice.system => ThemeMode.system,
    AppThemeChoice.light => ThemeMode.light,
    AppThemeChoice.dark || AppThemeChoice.amoled => ThemeMode.dark,
  };

  bool get isAmoled => mode == AppThemeChoice.amoled;

  Locale get locale => Locale(languageCode);

  ThemePreferences copyWith({
    AppThemeChoice? mode,
    String? accentColorHex,
    AppDensity? density,
    double? fontScale,
    double? cardRadius,
    bool? preferGrid,
    String? languageCode,
    String? backendUrl,
    String? aiMode,
    bool? allowPaidSarvam,
  }) => ThemePreferences(
    mode: mode ?? this.mode,
    accentColorHex: accentColorHex ?? this.accentColorHex,
    density: density ?? this.density,
    fontScale: fontScale ?? this.fontScale,
    cardRadius: cardRadius ?? this.cardRadius,
    preferGrid: preferGrid ?? this.preferGrid,
    languageCode: languageCode ?? this.languageCode,
    backendUrl: backendUrl ?? this.backendUrl,
    aiMode: aiMode ?? this.aiMode,
    allowPaidSarvam: allowPaidSarvam ?? this.allowPaidSarvam,
  );

  String toJsonString() => jsonEncode({
    'mode': mode.name,
    'accent_color_hex': accentColorHex,
    'density': density.name,
    'font_scale': fontScale,
    'card_radius': cardRadius,
    'prefer_grid': preferGrid,
    'language_code': languageCode,
    'backend_url': backendUrl,
    'ai_mode': aiMode,
    'allow_paid_sarvam': allowPaidSarvam,
  });

  factory ThemePreferences.fromJsonString(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return ThemePreferences(
      mode: AppThemeChoice.values.firstWhere(
        (e) => e.name == m['mode'],
        orElse: () => AppThemeChoice.system,
      ),
      accentColorHex: m['accent_color_hex'] as String? ?? '#0F766E',
      density: AppDensity.values.firstWhere(
        (e) => e.name == m['density'],
        orElse: () => AppDensity.normal,
      ),
      fontScale: ((m['font_scale'] as num?)?.toDouble() ?? 1.0).clamp(
        0.85,
        1.35,
      ),
      cardRadius: ((m['card_radius'] as num?)?.toDouble() ?? 14.0).clamp(
        4.0,
        26.0,
      ),
      preferGrid: m['prefer_grid'] as bool? ?? false,
      languageCode: m['language_code'] as String? ?? 'en',
      backendUrl: m['backend_url'] as String? ?? 'http://127.0.0.1:8000',
      aiMode: m['ai_mode'] as String? ?? 'freellmapi',
      allowPaidSarvam: m['allow_paid_sarvam'] as bool? ?? false,
    );
  }
}

const kAccentSwatches = <(String, String)>[
  ('Deep Teal', '#0F766E'),
  ('Indigo', '#3B5BDB'),
  ('Cobalt', '#2563EB'),
  ('Forest', '#15803D'),
  ('Terracotta', '#C2410C'),
  ('Plum', '#7C3AED'),
  ('Crimson', '#B91C1C'),
];

ThemeData buildAnythingTheme(ThemePreferences prefs, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final bg = isDark
      ? (prefs.isAmoled ? const Color(0xFF000000) : const Color(0xFF101216))
      : const Color(0xFFF7F6F2);
  final surface = isDark
      ? (prefs.isAmoled ? const Color(0xFF0A0B0E) : const Color(0xFF181B22))
      : const Color(0xFFFFFFFF);
  final border = isDark
      ? (prefs.isAmoled ? const Color(0xFF1E2028) : const Color(0xFF282C37))
      : const Color(0xFFE5E2DA);

  final accent = prefs.accentColor;
  final onAccent = accent.computeLuminance() > 0.45
      ? Colors.black
      : Colors.white;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
        surface: surface,
      ).copyWith(
        primary: accent,
        onPrimary: onAccent,
        surface: surface,
        surfaceContainerLowest: bg,
        surfaceContainerLow: isDark
            ? const Color(0xFF14171D)
            : const Color(0xFFF2F0EA),
        outlineVariant: border,
      );

  final visualDensity = switch (prefs.density) {
    AppDensity.compact => VisualDensity.compact,
    AppDensity.normal => VisualDensity.standard,
    AppDensity.comfortable => VisualDensity.comfortable,
  };

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    visualDensity: visualDensity,
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(prefs.cardRadius),
        side: BorderSide(color: border, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? const Color(0xFF14171D) : const Color(0xFFF4F2EC),
      contentPadding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: prefs.density == AppDensity.compact ? 10 : 14,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(prefs.cardRadius * 0.8),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(prefs.cardRadius * 0.8),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(prefs.cardRadius * 0.8),
        borderSide: BorderSide(color: prefs.accentColor, width: 1.5),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      elevation: 0,
      indicatorColor: prefs.accentColor.withValues(alpha: isDark ? 0.28 : 0.14),
      surfaceTintColor: Colors.transparent,
    ),
  );
}
