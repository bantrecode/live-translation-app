import 'package:flutter/material.dart';

/// Brand colours. Indigo -> cyan gradient is used for the logo, the record button and highlights.
const brandA = Color(0xFF6C7BFF);
const brandB = Color(0xFF22D3EE);
const brandGradient = LinearGradient(colors: [brandA, brandB], begin: Alignment.topLeft, end: Alignment.bottomRight);

const partnerColor = Color(0xFF7C8CFF); // the other side
const meColor = Color(0xFF2DD4BF); // me
const ocrColor = Color(0xFFF59E0B);
const liveColor = Color(0xFFFB7185);

/// Colours for people told apart by voice (Người 1, 2, 3...).
const speakerColors = [Color(0xFF7C8CFF), Color(0xFFF59E0B), Color(0xFFEC4899), Color(0xFF22D3EE), Color(0xFFA3E635), Color(0xFFC084FC)];

/// Surface palette (dark first; the light palette mirrors it).
class Palette {
  const Palette._(this.bg, this.panel, this.raised, this.border, this.textDim);
  final Color bg, panel, raised, border, textDim;

  static const dark = Palette._(Color(0xFF0B0F1A), Color(0xFF121827), Color(0xFF1A2236), Color(0xFF263049), Color(0xFF8B96B2));
  static const light = Palette._(Color(0xFFF3F5FB), Color(0xFFFFFFFF), Color(0xFFEEF1FA), Color(0xFFDCE1F0), Color(0xFF65708F));

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.dark ? Palette.dark : Palette.light;
  final scheme = ColorScheme.fromSeed(seedColor: brandA, brightness: b).copyWith(
    primary: b == Brightness.dark ? const Color(0xFF8E9BFF) : const Color(0xFF4F5FE8),
    secondary: brandB,
    surface: p.panel,
    surfaceContainerHighest: p.raised,
    outlineVariant: p.border,
    outline: p.textDim,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    textTheme: base.textTheme.apply(fontFamily: 'Segoe UI Variable', bodyColor: scheme.onSurface, displayColor: scheme.onSurface),
    dividerColor: p.border,
    cardTheme: CardThemeData(
      elevation: 0,
      color: p.panel,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.border)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.panel,
      indicatorColor: scheme.primary.withValues(alpha: 0.18),
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.raised,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(8), border: Border.all(color: p.border)),
      textStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
      waitDuration: const Duration(milliseconds: 400),
    ),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(p.border)),
  );
}
