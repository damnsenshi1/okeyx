class AppConfig {
  static const appName = 'OkeyX';
  /// Önizleme derlemesi (yalnız önizleme APK'sında true): Ayarlar'da sistem
  /// ekranlarını açan test menüsü görünür. Yayın derlemesinde kapalıdır.
  static const preview = bool.fromEnvironment('OKEYX_PREVIEW');
  static const versionName = String.fromEnvironment('OKEYX_VERSION', defaultValue: '1.1.35');
  /// Gizlilik, kullanım koşulları ve hesap silme sayfalarının adresi.
  static const legalBaseUrl = String.fromEnvironment('OKEYX_LEGAL_URL', defaultValue: 'https://senshilabs.com.tr/');
  static const buildNumber = int.fromEnvironment('OKEYX_BUILD', defaultValue: 389);
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  /// Google Cloud'daki "Web application" OAuth istemci kimliği (gizli değil).
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  // AdMob (sahip, 20.12.2026): altın reklamı ve elmas reklamı ayrı birimler.
  static const admobRewardedId = String.fromEnvironment('ADMOB_REWARDED_ID', defaultValue: 'ca-app-pub-7535388691423199/7655643944');
  static const admobRewardedDiamondId = String.fromEnvironment('ADMOB_REWARDED_DIAMOND_ID', defaultValue: 'ca-app-pub-7535388691423199/3652819754');
  static const admobInterstitialId = String.fromEnvironment('ADMOB_INTERSTITIAL_ID', defaultValue: 'ca-app-pub-3940256099942544/1033173712');
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://okeyx-mp-eu.onrender.com',
  );

  static bool get hasSupabase =>
      supabaseUrl.startsWith('https://') &&
      supabaseUrl.contains('.supabase.co') &&
      supabaseAnonKey.isNotEmpty;
}
