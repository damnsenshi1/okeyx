import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/config.dart';
import '../../core/remote_config.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/tile_widget.dart';
import 'auth_service.dart';
import '../../widgets/okx_ds.dart';

// Giriş ekranı tasarım dili (madde 22): koyu yeşil + altın OkeyX.
const _emerald = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1F8A5B), Color(0xFF0F5E3D)]);
const _gold = Color(0xFFE6B450);
const _goldHi = Color(0xFFFFE08A);

class LoginScreen extends StatefulWidget {
  final AuthService auth;
  final MobileRemoteConfig remoteConfig;

  const LoginScreen({
    super.key,
    required this.auth,
    required this.remoteConfig,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();

  bool _showEmail = false;
  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  String _busyLabel = '';
  String _message = '';
  bool _messageIsError = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {String? success, String working = 'Güvenli bağlantı kuruluyor…'}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '';
      _messageIsError = false;
      _busyLabel = working;
    });
    try {
      await action();
      if (mounted && success != null) {
        setState(() {
          _message = success;
          _messageIsError = false;
        });
      }
    } catch (error) {
      if ('$error'.contains('google_cancelled')) return;
      if (mounted) {
        setState(() {
          _message = '$error'.contains('google_no_id_token') || '$error'.contains('ApiException: 10')
              ? 'Google girişi ayarı tamamlanmamış (OAuth istemcisi). Şimdilik misafir ya da e-posta ile girebilirsin.'
              : _friendlyError(error);
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() { _busy = false; _busyLabel = ''; });
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_register) {
      await _run(
        () => widget.auth.signUpWithEmail(_email.text, _password.text, _name.text),
        success: 'Doğrulama bağlantısı e-postana gönderildi.',
        working: 'Hesabın güvenli şekilde oluşturuluyor…',
      );
    } else {
      await _run(() => widget.auth.signInWithEmail(_email.text, _password.text),working:'Hesabına giriş yapılıyor…');
    }
  }

  Future<void> _resetPassword() async {
    final controller = TextEditingController(text: _email.text);
    final email = await showDialog<String>(
      context: context,
      barrierColor: const Color(0xC0000805),
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF103326), Color(0xFF081A13)]),
              border: Border.all(color: _gold.withValues(alpha: .7), width: 1.3),
            ),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Row(children: [
                  Icon(Icons.lock_reset_rounded, color: _gold),
                  SizedBox(width: 8),
                  Text('Parolanı yenile', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _goldHi)),
                ]),
                const SizedBox(height: 6),
                const Text('Hesabına bağlı e-postayı yaz; yeni parola belirlemen için bağlantı gönderelim.', style: TextStyle(fontSize: 12.5, color: Color(0xFFB9D8C8), fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(controller: controller, keyboardType: TextInputType.emailAddress, autocorrect: false, autofocus: true, decoration: _dec(Icons.mail_rounded, 'E-posta')),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('VAZGEÇ', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white70)))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: const Color(0xFF2A1A05)), onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('BAĞLANTI GÖNDER', style: TextStyle(fontWeight: FontWeight.w900)))),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
    controller.dispose();
    if (email == null || email.isEmpty) return;
    await _run(
      () => widget.auth.resetPassword(email),
      success: 'Parola yenileme bağlantısı gönderildi.',
      working: 'Parola yenileme bağlantısı hazırlanıyor…',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: OkeyXColors.ink,
        body: OkxRoom(
          background: OkxAssetIndex.firstAvailable(const [OkxAssets.authBackground, OkxAssets.lobbyBackground]),
          dim: .22,
          child: Stack(children: [
            const Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Color(0x00041A10), Color(0x99041A10), Color(0xE6041A10)], stops: [.25, .55, 1]))))),
            const Positioned.fill(child: IgnorePointer(child: _FloatingTiles())),
            // Royal Night: solda lobideki karakter (geniş ekranlarda)
            Positioned.fill(child: LayoutBuilder(builder: (context, c) {
              if (!_showCharacter(c)) return const SizedBox.shrink();
              final h = c.maxHeight * .97;
              return Stack(children: [Positioned(
                left: 0,
                bottom: 0,
                height: h,
                width: h * .58,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(-40 * (1 - v), 0), child: child)),
                    child: OkxArt(OkxAssets.lobbyCharacter, fit: BoxFit.contain, alignment: Alignment.bottomLeft, placeholder: const SizedBox.shrink()),
                  ),
                ),
              )]);
            })),
            SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 460;
                final wide = constraints.maxWidth >= 640;
                final withCharacter = _showCharacter(constraints);
                // E-posta formu kısa (yatay telefon) ekranda: logo küçülür, alanlar iki
                // sütun olur; böylece klavye kapalıyken kaydırma gerekmez.
                final twoCol = _showEmail && compact;
                final hero = twoCol ? const SizedBox.shrink() : _hero(compact || !wide, logoH: withCharacter ? (constraints.maxHeight * .19).clamp(64.0, 130.0) : null);
                final panel = TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
                  child: OkxPanel(
                    radius: 24,
                    glow: true,
                    colors: const [Color(0xF2123A2A), Color(0xF2071A12)],
                    padding: EdgeInsets.fromLTRB(compact ? 16 : 22, compact ? 10 : 16, compact ? 16 : 22, compact ? 12 : 18),
                    child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: _showEmail ? _emailPanel(compact, twoCol: twoCol) : _quickPanel(compact)),
                  ),
                );
                // E-posta formunda klavye açılır: kaydırılabilir. Hızlı girişte içerik her
                // ekrana sığar (gerekirse orantılı küçülür, hiçbir şey kesilmez).
                // E-posta formu hep kaydırılabilir kapta (klavye açılınca alan
                // kaybolmasın); kısa ekranda iki sütun sayesinde klavye kapalıyken sığar.
                Widget frame(Widget child) => _showEmail
                    ? SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22, vertical: compact ? 8 : 18),
                        child: ConstrainedBox(constraints: BoxConstraints(minHeight: constraints.maxHeight - (compact ? 16 : 36)), child: Center(child: child)),
                      )
                    : Padding(
                        padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22, vertical: compact ? 6 : 14),
                        child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: constraints.maxWidth - (compact ? 28 : 44), child: child))),
                      );
                return frame(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: twoCol
                            ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: panel))
                            : withCharacter
                            ? Row(children: [
                                SizedBox(width: constraints.maxHeight * .97 * .5),
                                Expanded(
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 500),
                                      child: Column(mainAxisSize: MainAxisSize.min, children: [hero, SizedBox(height: compact ? 4 : 10), panel]),
                                    ),
                                  ),
                                ),
                              ])
                            : wide
                            ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [Expanded(flex: 50, child: hero), const SizedBox(width: 28), Expanded(flex: 50, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 500), child: panel))])
                            : Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: hero), SizedBox(height: compact ? 10 : 18), ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: panel)]),
                      ),
                );
              },
            ),
          ),
          ]),
        ),
      );

  bool _showCharacter(BoxConstraints c) => c.maxWidth >= 640 && c.maxWidth / math.max(1.0, c.maxHeight) > 1.45 && OkxAssetIndex.has(OkxAssets.lobbyCharacter);

  Widget _hero(bool compact, {double? logoH}) {
    final small = logoH != null;
    logoH ??= compact ? 170.0 : 250.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.elasticOut,
      builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(0, -60 * (1 - v)), child: Transform.scale(scale: .8 + .2 * v, child: child))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Logonun arkasında nefes alan renkli hale.
          _PulseHalo(
            size: logoH * 1.15,
            child: Hero(
              tag: 'okeyx-brand',
              child: Image.asset('assets/brand/okeyx_logo.webp', height: logoH, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
            ),
          ),
          if (!small) ...[
          SizedBox(height: compact ? 6 : 10),
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFE36B), Color(0xFFFF8A3D), Color(0xFFFF4D8D)]).createShader(r),
            child: Text('Arkadaşlarınla okey keyfi', textAlign: TextAlign.center, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 20 : 27, color: Colors.white, letterSpacing: .3)),
          ),
          const SizedBox(height: 6),
          Text('101 Okey • Klasik Okey • canlı rakipler • sohbet ve hediyeler', textAlign: TextAlign.center, style: TextStyle(color: OkeyXColors.muted, fontSize: compact ? 11 : 12.5, fontWeight: FontWeight.w700)),
          ],
          if (!compact && !small) ...[
            const SizedBox(height: 14),
            const Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              _GlowChip(label: 'SUNUCU DOĞRULAMALI', icon: Icons.verified_rounded, color: Color(0xFF3DF2D0)),
              _GlowChip(label: '4 KİŞİLİK CANLI MASA', icon: Icons.groups_rounded, color: Color(0xFFFF7AC6)),
              _GlowChip(label: 'SESLİ SOHBET', icon: Icons.graphic_eq_rounded, color: Color(0xFFFFCB45)),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _quickPanel(bool compact) => Column(
        key: const ValueKey('quick'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: OkxRibbon('Hoş Geldin', height: compact ? 36 : 42)),
          SizedBox(height: compact ? 2 : 6),
          Row(children: [
            const Expanded(child: Text('Yerini seç, masaya otur.', style: TextStyle(color: OkeyXColors.muted, fontSize: 12.5, fontWeight: FontWeight.w700))),
            Text('v${AppConfig.versionName}', style: const TextStyle(color: OkeyXColors.dim, fontSize: 10.5, fontWeight: FontWeight.w700)),
          ]),
          if (_busy) ...[
            const SizedBox(height: 10),
            Row(children: [const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: OkeyXColors.gold)), const SizedBox(width: 9), Expanded(child: Text(_busyLabel, style: const TextStyle(fontSize: 11.5, color: OkeyXColors.gold, fontWeight: FontWeight.w700)))]),
          ],
          SizedBox(height: compact ? 10 : 18),
          if (widget.remoteConfig.googleEnabled)
            _entryButton(order: 0, compact: compact, textIcon: 'G', label: 'GOOGLE İLE GİR', subtitle: 'Tek dokunuş • ilerlemen hesabında güvende', style: OkxButtonStyle.green, onTap: _busy ? null : () => _run(() => widget.auth.signInWithGoogle(), working: 'Google giriş ekranı açılıyor…')),
          if (widget.remoteConfig.googleEnabled) SizedBox(height: compact ? 8 : 10),
          _entryButton(order: 1, compact: compact, icon: Icons.person_rounded, label: 'MİSAFİR OYNA', subtitle: 'Hemen başla, sonra hesabını bağla', style: OkxButtonStyle.brass, onTap: _busy ? null : () => _run(widget.auth.signInAnonymously, working: 'Misafir oturumun hazırlanıyor…')),
          if (_message.isNotEmpty) ...[const SizedBox(height: 10), _messageView()],
          SizedBox(height: compact ? 8 : 10),
          _entryButton(order: 2, compact: compact, icon: Icons.mail_rounded, label: 'E-POSTA İLE GİR / KAYIT OL', subtitle: 'Hesabın varsa giriş yap, yoksa yeni hesap aç', style: OkxButtonStyle.purple, onTap: _busy ? null : () => setState(() { _showEmail = true; _message = ''; })),
        ],
      );

  Widget _emailPanel(bool compact, {bool twoCol = false}) => Form(
        key: _formKey,
        child: Column(
          key: const ValueKey('email'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: _busy ? null : () => setState(() => _showEmail = false),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x66000000), border: Border.all(color: OkeyXColors.line2)),
                    child: const Icon(Icons.arrow_back_rounded, size: 18, color: Color(0xFFFFE9B0)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: OkxTitle(_register ? 'Yeni hesap' : 'Hesabına giriş', size: 20)),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: const Color(0x55000000), borderRadius: BorderRadius.circular(12), border: Border.all(color: _gold.withValues(alpha: .35))),
              child: Row(children: [
                Expanded(child: _modeButton('GİRİŞ', !_register, () => setState(() => _register = false))),
                const SizedBox(width: 4),
                Expanded(child: _modeButton('KAYIT', _register, () => setState(() => _register = true))),
              ]),
            ),
            const SizedBox(height: 10),
            ..._fields(twoCol),
            if (!_register)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _busy ? null : _resetPassword, child: const Text('Parolamı unuttum', style: TextStyle(fontSize: 11.5))),
              )
            else
              const SizedBox(height: 10),
            if (_message.isNotEmpty) ...[_messageView(), const SizedBox(height: 8)],
            OkxButton(
              label: _busy ? 'BEKLE…' : (_register ? 'HESAP OLUŞTUR' : 'GİRİŞ YAP'),
              icon: _register ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
              height: compact ? 44 : 48,
              fontSize: 14,
              expand: true,
              onTap: _busy ? null : _submit,
            ),
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Devam ederek ', style: TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
              _link('Kullanım Koşulları', 'kullanim-kosullari.html'),
              const Text(' ve ', style: TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
              _link('Gizlilik Politikası', 'gizlilik.html'),
              const Text('nı kabul edersin.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
            ]),
          ],
        ),
      );


  InputDecoration _dec(IconData icon, String label) => InputDecoration(
        prefixIcon: Icon(icon, color: _gold),
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: const Color(0x33000000),
        labelStyle: const TextStyle(color: Color(0xFFB9D8C8), fontWeight: FontWeight.w700),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _gold.withValues(alpha: .35))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _goldHi, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: OkeyXColors.danger)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: OkeyXColors.danger, width: 1.6)),
      );

  List<Widget> _fields(bool twoCol) {
    final name = TextFormField(
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: _dec(Icons.person_rounded, 'Oyuncu adı'),
                validator: (value) => (value?.trim().length ?? 0) < 2 ? 'En az 2 karakter yaz.' : null,
              );
    final email = TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: _dec(Icons.mail_rounded, 'E-posta'),
              validator: (value) => !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value?.trim() ?? '') ? 'Geçerli bir e-posta yaz.' : null,
            );
    final pass = TextFormField(
              controller: _password,
              obscureText: _obscure,
              onFieldSubmitted: (_) => _submit(),
              decoration: _dec(Icons.lock_rounded, 'Parola').copyWith(
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: Colors.white60),
                ),
              ),
              validator: (value) => (value?.length ?? 0) < 8 ? 'En az 8 karakter yaz.' : null,
            );
    if (!twoCol) {
      return [
        if (_register) ...[name, const SizedBox(height: 9)],
        email,
        const SizedBox(height: 9),
        pass,
      ];
    }
    // Kısa ekran: iki sütun (kayıtta ad + e-posta üstte, parola altta tam genişlik).
    return _register
        ? [Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: name), const SizedBox(width: 9), Expanded(child: email)]), const SizedBox(height: 8), pass]
        : [Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: email), const SizedBox(width: 9), Expanded(child: pass)])];
  }

  Widget _entryButton({
    int order = 0,
    bool compact = false,
    IconData? icon,
    String? textIcon,
    required String label,
    required String subtitle,
    required OkxButtonStyle style,
    required VoidCallback? onTap,
  }) {
    final dark = style == OkxButtonStyle.brass;
    final google = style == OkxButtonStyle.green;
    final fg = google ? const Color(0xFF0B2A1C) : (dark ? okxTextDark : Colors.white);
    // Royal Night: altın metal çerçeveli, parlak dolgulu giriş düğmeleri.
    final fill = google
        ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFFFF), Color(0xFFEDE7F6)])
        : dark
            ? brassGradient
            : _emerald;
    // Düğmeler sırayla sağdan kayarak gelir.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 520 + order * 140),
      curve: Interval((order * 140) / (520 + order * 140), 1, curve: Curves.easeOutBack),
      builder: (context, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(60 * (1 - v), 0), child: child)),
      child: Opacity(
      opacity: onTap == null ? .55 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: compact ? 50 : 58,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: okxGoldRim,
            boxShadow: [
              BoxShadow(color: dark ? const Color(0xFF7A5414) : google ? const Color(0xFF6A5A90) : const Color(0xFF063A25), offset: const Offset(0, 3)),
              const BoxShadow(color: Color(0x80000000), blurRadius: 14, offset: Offset(0, 7)),
            ],
          ),
          child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: fill),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: textIcon != null
                    ? ShaderMask(
                        shaderCallback: (r) => const SweepGradient(colors: [Color(0xFF4285F4), Color(0xFF34A853), Color(0xFFFBBC05), Color(0xFFEA4335), Color(0xFF4285F4)]).createShader(r),
                        child: Text(textIcon, textAlign: TextAlign.center, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, color: Colors.white)),
                      )
                    : Icon(icon, color: fg, size: 23),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w900, letterSpacing: .4, shadows: google || dark ? null : const [Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1))])),
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: .78), fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, size: 18, color: fg.withValues(alpha: .8)),
            ],
          ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _link(String label, String page) => GestureDetector(
        onTap: () => launchUrl(Uri.parse('${AppConfig.legalBaseUrl}$page'), mode: LaunchMode.externalApplication),
        child: Text(label, style: const TextStyle(fontSize: 10.5, color: _goldHi, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationColor: _goldHi)),
      );

  Widget _messageView() => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: (_messageIsError ? OkeyXColors.danger : OkeyXColors.mint).withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: (_messageIsError ? OkeyXColors.danger : OkeyXColors.mint).withValues(alpha: .4)),
        ),
        child: Text(
          _message,
          textAlign: TextAlign.center,
          style: TextStyle(color: _messageIsError ? OkeyXColors.danger : OkeyXColors.mint, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      );

  Widget _modeButton(String label, bool selected, VoidCallback onTap) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            // Her iki durumda da degrade (seçili değilken saydam): AnimatedContainer
            // degradeden "yok"a geçişte eski rengi bırakıyordu.
            gradient: LinearGradient(
              colors: selected ? const [Color(0xFFFFE36B), Color(0xFFE6A52B)] : const [Color(0x00000000), Color(0x00000000)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: selected ? const Color(0xFF2A1A05) : const Color(0xFFB9D8C8), fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: .6),
          ),
        ),
      );

  String _friendlyError(Object error) {
    final text = '$error'.toLowerCase();
    if (text.contains('invalid login')) return 'E-posta veya parola yanlış.';
    if (text.contains('email not confirmed')) return 'Önce e-postandaki doğrulama bağlantısına dokun.';
    if (text.contains('already registered')) return 'Bu e-posta zaten kayıtlı.';
    if (text.contains('anonymous') && text.contains('disabled')) return 'Misafir girişi Supabase panelinde henüz açılmamış.';
    if (text.contains('oauth_browser_not_opened')) return 'Google giriş ekranı açılamadı.';
    if (text.contains('network') || text.contains('socket')) return 'İnternet bağlantısı kurulamadı.';
    if (text.contains('supabase_not_configured')) return 'Sunucu yapılandırması eksik.';
    if (text.contains('weak') && text.contains('password')) return 'Parola çok zayıf. Harf ve rakam karışık, en az 8 karakter kullan.';
    if (text.contains('rate limit') || text.contains('too many') || text.contains('429')) return 'Çok fazla deneme yapıldı. Birkaç dakika sonra tekrar dene.';
    if (text.contains('invalid') && text.contains('email')) return 'E-posta adresi geçersiz görünüyor.';
    if (text.contains('user not found') || text.contains('no user')) return 'Bu e-postayla kayıtlı hesap bulunamadı. Kayıt olabilirsin.';
    if (text.contains('timeout') || text.contains('timed out')) return 'Sunucu yanıt vermedi. Bağlantını kontrol edip tekrar dene.';
    return 'İşlem tamamlanamadı. Biraz sonra tekrar dene.';
  }
}


class _GlowChip extends StatelessWidget {
  const _GlowChip({required this.label, required this.icon, required this.color});
  final String label;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: color.withValues(alpha: .12),
          border: Border.all(color: color.withValues(alpha: .55)),
          boxShadow: [BoxShadow(color: color.withValues(alpha: .25), blurRadius: 12)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: .8, color: color)),
        ]),
      );
}

/// Logonun arkasında yavaşça büyüyüp küçülen renkli ışık halesi.
class _PulseHalo extends StatefulWidget {
  const _PulseHalo({required this.child, required this.size});
  final Widget child;
  final double size;
  @override
  State<_PulseHalo> createState() => _PulseHaloState();
}

class _PulseHaloState extends State<_PulseHalo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Telefonda "animasyonları kaldır" açıksa süs animasyonlarını durdur.
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: _c.duration!.inMilliseconds == 2600);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = Curves.easeInOut.transform(_c.value);
          return Stack(alignment: Alignment.center, children: [
            Container(
              width: widget.size * (.78 + .12 * t),
              height: widget.size * (.78 + .12 * t),
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [const Color(0xFFFF4D8D).withValues(alpha: .38 + .12 * t), const Color(0xFF6ABC95).withValues(alpha: .18), const Color(0x00000000)], stops: const [0, .55, 1])),
            ),
            Transform.translate(offset: Offset(0, -4 * t), child: child),
          ]);
        },
      );
}

/// Arka planda yavaşça süzülen okey taşları.
class _FloatingTiles extends StatefulWidget {
  const _FloatingTiles();
  @override
  State<_FloatingTiles> createState() => _FloatingTilesState();
}

class _FloatingTilesState extends State<_FloatingTiles> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();
  static const _tiles = [
    (0.06, 0.18, 7, 0, -.3, 44.0),
    (0.90, 0.12, 13, 1, .25, 38.0),
    (0.14, 0.80, 1, 2, .35, 36.0),
    (0.84, 0.78, 9, 3, -.2, 46.0),
    (0.48, 0.06, 4, 1, .12, 30.0),
    (0.56, 0.92, 11, 0, -.15, 32.0),
  ];
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Telefonda "animasyonları kaldır" açıksa süs animasyonlarını durdur.
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: _c.duration!.inMilliseconds == 2600);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) => LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Stack(children: [
            for (var i = 0; i < _tiles.length; i++)
              Builder(builder: (context) {
                final t = _tiles[i];
                final phase = _c.value * 2 * math.pi + i;
                return Positioned(
                  left: t.$1 * box.maxWidth - t.$6 / 2,
                  top: t.$2 * box.maxHeight + math.sin(phase) * 12,
                  child: Opacity(
                    opacity: .55,
                    child: Transform.rotate(
                      angle: t.$5 + math.sin(phase * .7) * .12,
                      child: SizedBox(width: t.$6, height: t.$6 * 1.42, child: TileWidget(tile: GameTile(id: 'f$i', number: t.$3, colorIndex: t.$4))),
                    ),
                  ),
                );
              }),
          ]),
        ),
      );
}
