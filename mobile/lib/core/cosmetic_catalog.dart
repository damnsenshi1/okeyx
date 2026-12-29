// Kozmetik kimlik → görünüm eşlemesi (sunucu kataloğuyla aynı). Sunucu testi
// tests/test_v48_cosmetics_complete.py satılan her ürünün burada ve oyunda bir
// karşılığı olduğunu doğrular: yeni ürün eklenip burası unutulursa test düşer.
import 'package:flutter/material.dart';

import '../widgets/chat_feed.dart' show chatName;

const Map<String, String> kNameColors = {
  'name_turquoise': '#2EE6D6',
  'name_orange': '#FF9A3C',
  'name_lime': '#B6F24A',
  'name_ice': '#A8ECFF',
  'name_lavender': '#C9A7FF',
  'name_coral': '#FF7F6E',
  'name_emerald': '#34E7A0',
  'name_sky': '#6EC6FF',
  'name_rose': '#FF7AB6',
  'name_gold': '#FFD45A',
  'name_violet': '#B48CFF',
  'name_ruby': '#FF5A5A',
  'name_rainbow': 'rainbow',
  'name_vip': '#FFE08A',
};

const Map<String, String> kBadgeEmojis = {
  'badge_yonca': '🍀',
  'badge_yildiz': '⭐',
  'badge_simsek': '⚡',
  'badge_okey101': '🏅',
  'badge_tac': '👑',
  'badge_star': '⭐',
  'badge_joker': '🃏',
  'badge_101': '💯',
  'badge_crown': '👑',
  'badge_diamond': '💎',
  'badge_vip': '🏅',
};

const Map<String, String> kTitleNames = {
  'title_zumrut': 'Zümrüt Usta',
  'title_turkuaz': 'Turkuaz Şah',
  'title_lacivert': 'Gece Kartalı',
  'title_yakut': 'Yakut Yürek',
  'title_canak': 'Çanak Kırıcı',
  'title_indicator': 'Gösterge Avcısı',
  'title_kahvehane': 'Kahvehane Ağası',
  'title_patient': 'Sabırlı Usta',
  'title_fast': 'Şimşek Eller',
  'title_dove': 'Çift Kumrusu',
  'title_king': 'Okey Kralı',
  'title_sultan': 'Masanın Sultanı',
  'title_bogaz_sampiyonu': 'Boğaz Şampiyonu',
  'title_bogaz_ustasi': 'Boğaz Ustası',
  'title_okey_hunter': 'Okey Avcısı',
  'title_pair_master': 'Çift Ustası',
  'title_series_master': 'Seri Ustası',
  'title_night_owl': 'Gece Kuşu',
  'title_table_legend': 'Masa Efsanesi',
  'title_comeback': 'Geri Dönüş Ustası',
  'title_veteran': '101 Veteranı',
  'title_lucky': 'Şanslı Taş',
  'title_bosphorus': 'Boğazın Kralı',
};

/// Kuşanılmış kozmetiklerle (loadout) isim: isim rengi + rozet. Masada, lobide,
/// sıralamada ve sonuç ekranında aynı görünür.
Widget cosmeticName(String name, Map<String, dynamic>? loadout, {double size = 12.5, Color fallback = Colors.white}) {
  final l = loadout ?? const <String, dynamic>{};
  final color = kNameColors['${l['name_color'] ?? ''}'];
  final badge = kBadgeEmojis['${l['badge'] ?? ''}'];
  final text = chatName(name, color, size: size, fallback: fallback);
  if (badge == null) return text;
  return Row(mainAxisSize: MainAxisSize.min, children: [
    Flexible(child: text),
    const SizedBox(width: 3),
    Text(badge, style: TextStyle(fontSize: size * .95)),
  ]);
}

String? cosmeticTitle(Map<String, dynamic>? loadout) => kTitleNames['${(loadout ?? const <String, dynamic>{})['title'] ?? ''}'];
