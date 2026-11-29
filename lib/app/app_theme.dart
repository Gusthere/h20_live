import 'package:material_ui/material_ui.dart';

/// Tokens semánticos de color para H2O Live (modos claro y oscuro).
@immutable
class H2oColors extends ThemeExtension<H2oColors> {
  const H2oColors({
    required this.canvas,
    required this.card,
    required this.border,
    required this.inputFill,
    required this.primary,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.refillTint,
    required this.neutralTint,
    required this.success,
    required this.danger,
    required this.warningBg,
    required this.warningBorder,
  });

  final Color canvas;
  final Color card;
  final Color border;
  final Color inputFill;
  final Color primary;
  final Color accent;
  final Color ink;
  final Color muted;
  final Color refillTint;
  final Color neutralTint;
  final Color success;
  final Color danger;
  final Color warningBg;
  final Color warningBorder;

  static const light = H2oColors(
    canvas: Color(0xFFF4F9FC),
    card: Color(0xFFFFFFFF),
    border: Color(0xFFDCEAF3),
    inputFill: Color(0xFFF8FBFD),
    primary: Color(0xFF0284C7),
    accent: Color(0xFF0891B2),
    ink: Color(0xFF0F172A),
    muted: Color(0xFF475569),
    refillTint: Color(0xFFE0F2FE),
    neutralTint: Color(0xFFF1F5F9),
    success: Color(0xFF16A34A),
    danger: Color(0xFFDC2626),
    warningBg: Color(0xFFFFF7ED),
    warningBorder: Color(0xFFF97316),
  );

  static const dark = H2oColors(
    canvas: Color(0xFF0B1220),
    card: Color(0xFF131E30),
    border: Color(0xFF233349),
    inputFill: Color(0xFF0F1828),
    primary: Color(0xFF38BDF8),
    accent: Color(0xFF22D3EE),
    ink: Color(0xFFF1F5F9),
    muted: Color(0xFF94A3B8),
    refillTint: Color(0xFF102B42),
    neutralTint: Color(0xFF1B273A),
    success: Color(0xFF4ADE80),
    danger: Color(0xFFF87171),
    warningBg: Color(0xFF2A1D12),
    warningBorder: Color(0xFFFB923C),
  );

  static H2oColors of(BuildContext context) {
    return Theme.of(context).extension<H2oColors>() ??
        (Theme.of(context).brightness == Brightness.dark ? dark : light);
  }

  @override
  H2oColors copyWith({
    Color? canvas,
    Color? card,
    Color? border,
    Color? inputFill,
    Color? primary,
    Color? accent,
    Color? ink,
    Color? muted,
    Color? refillTint,
    Color? neutralTint,
    Color? success,
    Color? danger,
    Color? warningBg,
    Color? warningBorder,
  }) {
    return H2oColors(
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      border: border ?? this.border,
      inputFill: inputFill ?? this.inputFill,
      primary: primary ?? this.primary,
      accent: accent ?? this.accent,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      refillTint: refillTint ?? this.refillTint,
      neutralTint: neutralTint ?? this.neutralTint,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      warningBg: warningBg ?? this.warningBg,
      warningBorder: warningBorder ?? this.warningBorder,
    );
  }

  @override
  H2oColors lerp(ThemeExtension<H2oColors>? other, double t) {
    if (other is! H2oColors) return this;
    return H2oColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      inputFill: Color.lerp(inputFill, other.inputFill, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      refillTint: Color.lerp(refillTint, other.refillTint, t)!,
      neutralTint: Color.lerp(neutralTint, other.neutralTint, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      warningBorder: Color.lerp(warningBorder, other.warningBorder, t)!,
    );
  }
}

/// Tema global de H2O Live (sistema visual minimalista basado en ui-ux-pro-max).
class AppTheme {
  const AppTheme._();

  static const double cardRadius = 16;
  static const double controlRadius = 12;

  static ThemeData light() => _build(
    brightness: Brightness.light,
    tokens: H2oColors.light,
  );

  static ThemeData dark() => _build(
    brightness: Brightness.dark,
    tokens: H2oColors.dark,
  );

  static ThemeData _build({
    required Brightness brightness,
    required H2oColors tokens,
  }) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0284C7),
      brightness: brightness,
      primary: tokens.primary,
      secondary: tokens.accent,
      surface: tokens.card,
      error: tokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      extensions: [tokens],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        backgroundColor: tokens.card,
        foregroundColor: tokens.ink,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: tokens.ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: tokens.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.inputFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        labelStyle: TextStyle(color: tokens.muted, fontSize: 13),
        hintStyle: TextStyle(
          color: tokens.muted.withValues(alpha: 0.7),
          fontSize: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: tokens.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: tokens.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: tokens.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: tokens.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: tokens.danger, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.primary,
          foregroundColor: isDark ? const Color(0xFF062033) : Colors.white,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.ink,
          side: BorderSide(color: tokens.border),
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: tokens.refillTint,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? tokens.primary : tokens.muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? tokens.primary : tokens.muted,
            size: 23,
          );
        }),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.border,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
      ),
    );
  }
}
