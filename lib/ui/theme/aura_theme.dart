import 'package:material_ui/material_ui.dart';

/// Exact palette port from `python/ui/theme.py` (`THEMES`).
@immutable
class AuraPalette extends ThemeExtension<AuraPalette> {
  final String key;
  final String label;
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceHover;
  final Color surfaceSelected;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentHover;
  final Color danger;

  const AuraPalette({
    required this.key,
    required this.label,
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentHover,
    required this.danger,
  });

  static const AuraPalette dark = AuraPalette(
    key: 'dark',
    label: 'Dark',
    brightness: Brightness.dark,
    bg: Color(0xFF14161A),
    surface: Color(0xFF1C1F26),
    surfaceHover: Color(0xFF262A33),
    surfaceSelected: Color(0xFF2A2440),
    border: Color(0xFF2E323C),
    textPrimary: Color(0xFFEDEFF2),
    textSecondary: Color(0xFF9AA0AC),
    accent: Color(0xFF6C5CE7),
    accentHover: Color(0xFF8475F0),
    danger: Color(0xFFE05C5C),
  );

  static const AuraPalette light = AuraPalette(
    key: 'light',
    label: 'Light',
    brightness: Brightness.light,
    bg: Color(0xFFF7F7F9),
    surface: Color(0xFFFFFFFF),
    surfaceHover: Color(0xFFEFEFF4),
    surfaceSelected: Color(0xFFE6E1FB),
    border: Color(0xFFDCDCE3),
    textPrimary: Color(0xFF1C1E22),
    textSecondary: Color(0xFF6B7280),
    accent: Color(0xFF6C5CE7),
    accentHover: Color(0xFF5848C2),
    danger: Color(0xFFD43F3F),
  );

  static const AuraPalette midnightBlue = AuraPalette(
    key: 'midnight_blue',
    label: 'Midnight Blue',
    brightness: Brightness.dark,
    bg: Color(0xFF0B1220),
    surface: Color(0xFF121B2E),
    surfaceHover: Color(0xFF1B2740),
    surfaceSelected: Color(0xFF1E2F52),
    border: Color(0xFF22304A),
    textPrimary: Color(0xFFE7ECF7),
    textSecondary: Color(0xFF8B97AE),
    accent: Color(0xFF3D8BFF),
    accentHover: Color(0xFF5FA0FF),
    danger: Color(0xFFE0625C),
  );

  static const AuraPalette warmAmber = AuraPalette(
    key: 'warm_amber',
    label: 'Warm Amber',
    brightness: Brightness.dark,
    bg: Color(0xFF1A1512),
    surface: Color(0xFF241D18),
    surfaceHover: Color(0xFF332821),
    surfaceSelected: Color(0xFF3D2C1A),
    border: Color(0xFF3A2F27),
    textPrimary: Color(0xFFF4ECE3),
    textSecondary: Color(0xFFB3A18E),
    accent: Color(0xFFE08A3C),
    accentHover: Color(0xFFEFA257),
    danger: Color(0xFFE0615C),
  );

  static const List<AuraPalette> all = [
    dark,
    light,
    midnightBlue,
    warmAmber,
  ];

  static AuraPalette byKey(String key) {
    for (final p in all) {
      if (p.key == key) return p;
    }
    return dark;
  }

  @override
  AuraPalette copyWith({
    String? key,
    String? label,
    Brightness? brightness,
    Color? bg,
    Color? surface,
    Color? surfaceHover,
    Color? surfaceSelected,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accentHover,
    Color? danger,
  }) {
    return AuraPalette(
      key: key ?? this.key,
      label: label ?? this.label,
      brightness: brightness ?? this.brightness,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceSelected: surfaceSelected ?? this.surfaceSelected,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      accentHover: accentHover ?? this.accentHover,
      danger: danger ?? this.danger,
    );
  }

  @override
  AuraPalette lerp(ThemeExtension<AuraPalette>? other, double t) {
    if (other is! AuraPalette) return this;
    return AuraPalette(
      key: t < 0.5 ? key : other.key,
      label: t < 0.5 ? label : other.label,
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceSelected: Color.lerp(surfaceSelected, other.surfaceSelected, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentHover: Color.lerp(accentHover, other.accentHover, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension AuraThemeContext on BuildContext {
  AuraPalette get auraColors =>
      Theme.of(this).extension<AuraPalette>() ?? AuraPalette.dark;
}

ThemeData buildAuraTheme(String themeKey) {
  final p = AuraPalette.byKey(themeKey);
  final scheme = ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: p.brightness,
    surface: p.surface,
    primary: p.accent,
    error: p.danger,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    dividerColor: p.border,
    extensions: <ThemeExtension<dynamic>>[p],
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.surfaceSelected,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(color: p.accent);
        }
        return IconThemeData(color: p.textSecondary);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            color: p.accent,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          );
        }
        return TextStyle(
          color: p.textSecondary,
          fontSize: 12,
        );
      }),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      inactiveTrackColor: p.border,
      thumbColor: p.textPrimary,
      overlayColor: p.accent.withValues(alpha: 0.16),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
    ),
  );
}
