import 'package:flutter/material.dart';

/// OKEYX A+C tasarım sistemi: sıcak kahvehane masası + siyah, neon yeşil,
/// zümrüt ve altın premium arayüz. Eski adlar korunur (tüm ekranlar bunları
/// kullanıyor), değerleri yeni sisteme göre güncellendi.
abstract final class OkeyXColors {
  static const ink = Color(0xFF070B0A);
  static const night = Color(0xFF0B1210);
  static const deep = Color(0xFF111B17);
  static const panel = Color(0xF2111C17);
  static const panelSoft = Color(0xE616251E);
  static const teal = Color(0xFF17B77A);
  /// Olumlu/aktif vurgu: neon yeşil.
  static const cyan = Color(0xFF4DFFC1);
  static const electricBlue = Color(0xFF40C8FF);
  /// Altın vurgu: para, seviye, ödül, ikincil eylem.
  static const gold = Color(0xFFE2B24A);
  static const amber = Color(0xFFF29A0E);
  static const flame = Color(0xFFC2412F);
  /// Ana eylem, canlı, çevrimiçi, işine yarayan taş.
  static const mint = Color(0xFF56F5A6);
  static const neon = Color(0xFF4DFFC1);
  static const emerald = Color(0xFF14573F);
  static const danger = Color(0xFFFF5470);
  static const ruby = Color(0xFFFF4D8D);
  static const rubyDeep = Color(0xFF8F2637);

  static const cream = Color(0xFFF6EBD3);
  static const text = Color(0xFFF6F2E8);
  static const muted = Color(0xFFA9BFB3);
  static const dim = Color(0xFF6F8A7C);
  static const line = Color(0xFF21392E);
  static const line2 = Color(0xFF2E4A3C);
  static const brassLight = Color(0xFFF3D27F);
  static const brass = Color(0xFFE2B24A);
  static const brassDark = Color(0xFFB9862A);
  static const brassShadow = Color(0xFF6A4512);
  static const felt = Color(0xFF145C43);
  static const feltDark = Color(0xFF0F4A35);
  static const wood = Color(0xFF5A3520);

  // Taş renkleri: canlı ve kolay okunur.
  static const tileRed = Color(0xFFE5392F);
  static const tileBlue = Color(0xFF1E63E9);
  static const tileBlack = Color(0xFF17181A);
  static const tileYellow = Color(0xFFF29A0E);
}

/// Yazı tipleri (pubspec.yaml'da paketlenir).
abstract final class OkeyXFonts {
  static const sans = 'Nunito';
  static const serif = 'Fraunces';
  static const number = 'NunitoBlack';
}

ThemeData buildOkeyXTheme() {
  const scheme = ColorScheme.dark(
    primary: OkeyXColors.neon,
    onPrimary: Color(0xFF04241A),
    secondary: OkeyXColors.gold,
    onSecondary: Color(0xFF241603),
    surface: OkeyXColors.deep,
    onSurface: OkeyXColors.text,
    error: OkeyXColors.danger,
    onError: Colors.white,
  );

  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: OkeyXFonts.sans);
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: OkeyXColors.ink,
    dividerColor: OkeyXColors.line,
    splashColor: OkeyXColors.gold.withValues(alpha: .10),
    highlightColor: OkeyXColors.gold.withValues(alpha: .06),
    textTheme: base.textTheme.apply(bodyColor: OkeyXColors.text, displayColor: OkeyXColors.text, fontFamily: OkeyXFonts.sans),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xF20D1612),
      contentTextStyle: const TextStyle(color: OkeyXColors.cream, fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: OkeyXColors.line2)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFA0F1914),
      titleTextStyle: const TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w700, fontSize: 20, color: OkeyXColors.cream),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: OkeyXColors.line2, width: 1.2),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Color(0xFA0F1914), modalBackgroundColor: Color(0xFA0F1914)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x66000000),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      labelStyle: const TextStyle(color: OkeyXColors.muted, fontWeight: FontWeight.w700),
      floatingLabelStyle: const TextStyle(color: OkeyXColors.gold, fontWeight: FontWeight.w800),
      hintStyle: const TextStyle(color: OkeyXColors.dim),
      prefixIconColor: OkeyXColors.gold,
      suffixIconColor: OkeyXColors.muted,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: OkeyXColors.line2, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: OkeyXColors.gold, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: OkeyXColors.danger),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: OkeyXColors.neon,
        foregroundColor: const Color(0xFF04241A),
        disabledBackgroundColor: const Color(0xFF1A2A22),
        shape: rounded,
        textStyle: const TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800, letterSpacing: .4),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: OkeyXColors.neon,
        foregroundColor: const Color(0xFF04241A),
        shape: rounded,
        textStyle: const TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: OkeyXColors.cream,
        backgroundColor: const Color(0x660A1310),
        side: const BorderSide(color: OkeyXColors.line2, width: 1.3),
        shape: rounded,
        textStyle: const TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: OkeyXColors.gold, textStyle: const TextStyle(fontWeight: FontWeight.w800)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0x10FFEBC8),
      selectedColor: OkeyXColors.neon.withValues(alpha: .85),
      secondarySelectedColor: OkeyXColors.neon,
      side: const BorderSide(color: OkeyXColors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(color: OkeyXColors.cream, fontWeight: FontWeight.w800, fontSize: 12),
      secondaryLabelStyle: const TextStyle(color: Color(0xFF241603), fontWeight: FontWeight.w800, fontSize: 12),
      checkmarkColor: const Color(0xFF241603),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0xFFA9BFB3)),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? OkeyXColors.neon : const Color(0x22FFFFFF)),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: OkeyXColors.neon,
      inactiveTrackColor: const Color(0x66000000),
      thumbColor: const Color(0xFFFFF4D6),
      overlayColor: OkeyXColors.neon.withValues(alpha: .12),
      trackHeight: 5,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: OkeyXColors.neon, linearTrackColor: Color(0x66000000)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: const Color(0xFFFFE9B0), highlightColor: OkeyXColors.gold.withValues(alpha: .10))),
    popupMenuTheme: PopupMenuThemeData(color: const Color(0xFA0F1914), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: OkeyXColors.line2))),
  );
}

/// Ekran arka planı: siyaha yakın zümrüt.
const okeyXBackdrop = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B1230), Color(0xFF070B0A), Color(0xFF130D20)],
  ),
);
