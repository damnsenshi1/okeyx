import 'package:flutter/material.dart';

/// OKEYX "Royal Night" tasarım kimliği (20.12): İstanbul gecesi — gece
/// moru/lacivert zemin, parlak altın kenarlar, pembe çiçek vurgusu.
/// Mod renkleri: 101 yakut, Klasik zümrüt, VIP/Elite mor. Eski adlar
/// korunur (tüm ekranlar bunları kullanıyor); değerler yeni kimliğe göre
/// güncellendi. Yeni kod ortak bileşenleri `widgets/okx_ds.dart` içinden kullanır.
abstract final class OkeyXColors {
  static const ink = Color(0xFF0B051D);
  static const night = Color(0xFF130832);
  static const deep = Color(0xFF1B0C43);
  static const panel = Color(0xF21B0C43);
  static const panelSoft = Color(0xE6251356);
  static const teal = Color(0xFF17B07E);
  /// Olumlu/aktif vurgu: neon yeşil.
  static const cyan = Color(0xFF34E7A0);
  static const electricBlue = Color(0xFF4D7CFF);
  /// Altın vurgu: para, seviye, ödül, ikincil eylem.
  static const gold = Color(0xFFE2B24A);
  static const amber = Color(0xFFF29A0E);
  static const flame = Color(0xFFC2412F);
  /// Ana eylem, canlı, çevrimiçi, işine yarayan taş.
  static const mint = Color(0xFF34E7A0);
  static const neon = Color(0xFF34E7A0);
  static const emerald = Color(0xFF0F6B4A);
  /// Kontrollü mor vurgu (şans oyunları, VIP, özel içerik).
  static const violet = Color(0xFF7B3FE4);
  static const violetDeep = Color(0xFF3A1677);
  static const navy = Color(0xFF16083B);
  static const navyLight = Color(0xFF2F1770);
  static const danger = Color(0xFFFF5470);
  static const ruby = Color(0xFFFF4D8D);
  static const rubyDeep = Color(0xFF8F2637);

  /// Pembe çiçek (begonvil) vurgusu: küçük süsler, bildirim parıltısı.
  static const blossom = Color(0xFFFF5FB8);
  /// Kraliyet moru: VIP/Elite ve şerit başlıklar.
  static const royal = Color(0xFF7A2FE0);
  static const royalDeep = Color(0xFF3B0F80);

  static const cream = Color(0xFFF6EBD3);
  static const text = Color(0xFFF6F2E8);
  static const muted = Color(0xFFC2B6E2);
  static const dim = Color(0xFF8476B0);
  static const line = Color(0xFF2D1A60);
  static const line2 = Color(0xFF412885);
  static const brassLight = Color(0xFFF3D27F);
  static const brass = Color(0xFFE2B24A);
  static const brassDark = Color(0xFFB9862A);
  static const brassShadow = Color(0xFF6A4512);
  static const felt = Color(0xFF145C43);
  static const feltDark = Color(0xFF0F4A35);
  static const wood = Color(0xFF5A3520);

  // Taş renkleri: canlı ve kolay okunur.
  static const tileRed = Color(0xFFD62C22); // fildişi taşta daha net (eski E5392F)
  static const tileBlue = Color(0xFF1E63E9);
  static const tileBlack = Color(0xFF17181A);
  static const tileYellow = Color(0xFFE08600); // fildişi taşta daha net (eski F29A0E)
}

/// Yazı tipleri (pubspec.yaml'da paketlenir).
abstract final class OkeyXFonts {
  static const sans = 'Nunito';
  /// Başlık yazısı: 20.11.23'te oyun kimliğine uygun kalın yuvarlak yazı.
  static const serif = 'NunitoBlack';
  static const classicSerif = 'Fraunces';
  static const number = 'NunitoBlack';
}

ThemeData buildOkeyXTheme() {
  const scheme = ColorScheme.dark(
    primary: OkeyXColors.gold,
    onPrimary: Color(0xFF241603),
    secondary: OkeyXColors.mint,
    onSecondary: OkeyXColors.ink,
    surface: OkeyXColors.deep,
    onSurface: OkeyXColors.text,
    error: OkeyXColors.danger,
    onError: Colors.white,
  );

  const rounded = StadiumBorder();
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
      backgroundColor: const Color(0xF2130832),
      contentTextStyle: const TextStyle(color: OkeyXColors.cream, fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: OkeyXColors.line2)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFA150839),
      titleTextStyle: const TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w700, fontSize: 20, color: OkeyXColors.cream),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: Color(0xCCE7B54C), width: 2),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: const Color(0xFA150839), modalBackgroundColor: const Color(0xFA150839), shape: RoundedRectangleBorder(borderRadius: const BorderRadius.vertical(top: Radius.circular(22)), side: const BorderSide(color: Color(0xCCE7B54C), width: 2))),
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
        backgroundColor: OkeyXColors.gold,
        foregroundColor: const Color(0xFF241603),
        disabledBackgroundColor: const Color(0xFF271753),
        shape: rounded,
        textStyle: const TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800, letterSpacing: .4),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: OkeyXColors.gold,
        foregroundColor: const Color(0xFF241603),
        shape: rounded,
        textStyle: const TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: OkeyXColors.cream,
        backgroundColor: const Color(0x66130832),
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
      selectedColor: OkeyXColors.gold.withValues(alpha: .85),
      secondarySelectedColor: OkeyXColors.gold,
      side: const BorderSide(color: OkeyXColors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(color: OkeyXColors.cream, fontWeight: FontWeight.w800, fontSize: 12),
      secondaryLabelStyle: const TextStyle(color: Color(0xFF241603), fontWeight: FontWeight.w800, fontSize: 12),
      checkmarkColor: const Color(0xFF241603),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0xFFAEB8D8)),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? OkeyXColors.neon : const Color(0x22FFFFFF)),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: OkeyXColors.gold,
      inactiveTrackColor: const Color(0x66000000),
      thumbColor: const Color(0xFFFFF4D6),
      overlayColor: OkeyXColors.gold.withValues(alpha: .12),
      trackHeight: 5,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: OkeyXColors.cyan, linearTrackColor: Color(0x66000000)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: const Color(0xFFFFE9B0), highlightColor: OkeyXColors.gold.withValues(alpha: .10))),
    popupMenuTheme: PopupMenuThemeData(color: const Color(0xFA150839), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: OkeyXColors.line2))),
  );
}

/// Ekran arka planı: koyu lacivert, köşelerde zümrüt ve mor ışık.
const okeyXBackdrop = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B0B49), Color(0xFF0E0526), Color(0xFF16083D)],
  ),
);

/// Ortak ölçüler: köşe, boşluk, gölge ve yazı stilleri. Yeni bileşenler ve
/// yenilenen ekranlar sabit sayı yerine bunları kullanır.
abstract final class OkxRadius {
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

abstract final class OkxSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
}

abstract final class OkxShadows {
  static const card = [
    BoxShadow(color: Color(0x99070215), blurRadius: 22, offset: Offset(0, 10)),
  ];
  static const soft = [
    BoxShadow(color: Color(0x66070215), blurRadius: 12, offset: Offset(0, 5)),
  ];
  static const goldGlow = [
    BoxShadow(color: Color(0x66FFC845), blurRadius: 22, spreadRadius: -2),
  ];
}

abstract final class OkxText {
  /// Büyük oyun başlığı (kart adları): kalın, altın gölgeli.
  static const display = TextStyle(fontFamily: OkeyXFonts.number, fontSize: 30, height: 1.0, color: Color(0xFFFFF3D0), shadows: [
    Shadow(color: Color(0xFF6A3E06), offset: Offset(0, 2)),
    Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 3)),
  ]);
  static const title = TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w900, fontSize: 18, color: OkeyXColors.cream, height: 1.1);
  static const subtitle = TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w700, fontSize: 12, color: OkeyXColors.muted, height: 1.2);
  static const body = TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w600, fontSize: 13, color: OkeyXColors.text, height: 1.3);
  static const label = TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: .6, color: OkeyXColors.cream);
  static const number = TextStyle(fontFamily: OkeyXFonts.sans, fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white);
}
