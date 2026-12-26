import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/config.dart';
import '../../core/remote_config.dart';
import '../../widgets/okx_kit.dart';
import 'auth_service.dart';
import '../../widgets/okx_ds.dart';

// Giriş ekranı (sahibin onayladığı tasarım, 26.12.2026): solda Boğaz manzarası
// ve okey masası, sağda logo ve giriş düğmeleri.
const _night = Color(0xFF020C1D);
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
      barrierColor: const Color(0xC0010714),
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF12264A), Color(0xFF07142B)]),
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
                const Text('Hesabına bağlı e-postayı yaz; yeni parola belirlemen için bağlantı gönderelim.', style: TextStyle(fontSize: 12.5, color: Color(0xFFB4C3DA), fontWeight: FontWeight.w700)),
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
        backgroundColor: _night,
        body: LayoutBuilder(builder: (context, screen) {
          final w = screen.maxWidth, h = screen.maxHeight;
          final wide = w > h * 1.15;
          // Manzara solda; sağ taraf düğmelere ayrılır. Dar/dik ekranda
          // manzara üstte kalır, sütun altta durur.
          final sceneW = wide ? math.max(h * 1.02, w * .54).clamp(0.0, w * .6).toDouble() : w;
          return Stack(children: [
            Positioned(left: 0, top: 0, bottom: wide ? 0 : null, width: sceneW, height: wide ? null : h * .52, child: _LoginScene(wide: wide)),
            // Sütunun arkasında çok hafif sıcak ışık: sağ taraf düz siyah kalmaz.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: Alignment(wide ? .56 : 0, wide ? -.62 : .05), radius: .62, colors: const [Color(0x38D9A04A), Color(0x12D9A04A), Color(0x00000000)], stops: const [0, .5, 1]),
                  ),
                ),
              ),
            ),
            if (_showEmail) const Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Color(0x8C020A18)))),
            SafeArea(
              left: false,
              child: _showEmail ? _emailLayout() : _welcomeLayout(wide: wide, sceneW: sceneW),
            ),
          ]);
        }),
      );

  Widget _welcomeLayout({required bool wide, required double sceneW}) => Padding(
        padding: EdgeInsets.only(left: wide ? sceneW : 0),
        child: Align(
          alignment: wide ? Alignment.center : const Alignment(0, .8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            // Her ekrana sığar: gerekirse sütunun tamamı orantılı küçülür.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(width: 310, child: _welcomeColumn()),
            ),
          ),
        ),
      );

  Widget _welcomeColumn() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x4DE6B450), blurRadius: 34)]),
              child: Hero(tag: 'okeyx-brand', child: Image.asset('assets/brand/okeyx_logo.webp', height: 98, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
            ),
          ),
          const SizedBox(height: 10),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF3D2), Color(0xFFE9BE74)]).createShader(r),
            child: const Text('Masan hazır.', textAlign: TextAlign.center, style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 40, height: 1.1, color: Colors.white)),
          ),
          const SizedBox(height: 3),
          const Text('Çayını al, yerine otur.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFFD3D2CC))),
          const SizedBox(height: 18),
          if (widget.remoteConfig.googleEnabled) ...[
            _entryButton(
              label: 'Google ile devam et',
              leading: const _GoogleMark(size: 25),
              background: Colors.white,
              foreground: const Color(0xFF15171C),
              onTap: () => _run(() => widget.auth.signInWithGoogle(), working: 'Google giriş ekranı açılıyor…'),
            ),
            const SizedBox(height: 12),
          ],
          _entryButton(
            label: 'Misafir olarak oyna',
            leading: const Icon(Icons.person_outline_rounded, size: 28, color: Color(0xFFF6D997)),
            background: const Color(0xB3071328),
            foreground: const Color(0xFFF9E2AE),
            border: const Color(0xFFDDB464),
            onTap: () => _run(widget.auth.signInAnonymously, working: 'Misafir oturumun hazırlanıyor…'),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _gold)),
              const SizedBox(width: 9),
              Flexible(child: Text(_busyLabel, style: const TextStyle(fontSize: 13, color: _goldHi, fontWeight: FontWeight.w700))),
            ]),
          ],
          if (_message.isNotEmpty) ...[const SizedBox(height: 10), _messageView()],
          const SizedBox(height: 2),
          Center(
            child: TextButton(
              onPressed: _busy ? null : () => setState(() { _showEmail = true; _message = ''; }),
              child: const Text('E-posta ile giriş', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Color(0xFFEFE8D6), decoration: TextDecoration.underline, decorationColor: Color(0xFFBDB6A4))),
            ),
          ),
        ],
      );

  /// E-posta formu: klavye açılınca kaydırılır; kısa ekranda iki sütun olur ve
  /// klavye kapalıyken kaydırmadan sığar.
  Widget _emailLayout() => LayoutBuilder(builder: (context, c) {
        final compact = c.maxHeight < 460;
        final pad = compact ? 8.0 : 18.0;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22, vertical: pad),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0, c.maxHeight - pad * 2)),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: compact ? 680 : 500),
                child: Container(
                  padding: EdgeInsets.fromLTRB(compact ? 16 : 22, compact ? 10 : 16, compact ? 16 : 22, compact ? 12 : 18),
                  decoration: BoxDecoration(
                    color: const Color(0xF2091934),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0x66E7BE70)),
                    boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 28, offset: Offset(0, 12))],
                  ),
                  child: _emailPanel(compact, twoCol: compact),
                ),
              ),
            ),
          ),
        );
      });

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
              _link('Kullanım Koşulları', 'kosullar'),
              const Text(' ve ', style: TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
              _link('Gizlilik Politikası', 'policy'),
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
        labelStyle: const TextStyle(color: Color(0xFFB4C3DA), fontWeight: FontWeight.w700),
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
    required String label,
    required Widget leading,
    required Color background,
    required Color foreground,
    required VoidCallback onTap,
    Color? border,
  }) =>
      Semantics(
        button: true,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: _busy ? .55 : 1,
          child: Material(
            color: background,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: border == null ? BorderSide.none : BorderSide(color: border, width: 1.6)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _busy ? null : onTap,
              child: SizedBox(
                height: 54,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 30, child: Center(child: leading)),
                  const SizedBox(width: 14),
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: foreground))),
                ]),
              ),
            ),
          ),
        ),
      );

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
            style: TextStyle(color: selected ? const Color(0xFF2A1A05) : const Color(0xFFB4C3DA), fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: .6),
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


/// Giriş manzarası: sağ kenarı gece rengine yumuşakça erir.
class _LoginScene extends StatelessWidget {
  const _LoginScene({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: Stack(fit: StackFit.expand, children: [
          Image.asset('assets/okx/backgrounds/login_scene.webp', fit: BoxFit.cover, alignment: wide ? const Alignment(-1, .45) : Alignment.center, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: wide ? Alignment.centerLeft : Alignment.topCenter,
                end: wide ? Alignment.centerRight : Alignment.bottomCenter,
                colors: const [Color(0x00020C1D), _night],
                stops: const [.8, 1],
              ),
            ),
          ),
        ]),
      );
}

/// Google'ın dört renkli "G" işareti.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _GoogleMarkPainter());
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .205;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    double rad(double d) => d * math.pi / 180;
    void arc(double from, double sweep, Color color) => canvas.drawArc(
          rect,
          rad(from),
          rad(sweep),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = color,
        );
    arc(-153, 109, const Color(0xFFEA4335));
    arc(153, 55, const Color(0xFFFBBC05));
    arc(46, 108, const Color(0xFF34A853));
    arc(-1, 48, const Color(0xFF4285F4));
    canvas.drawRect(Rect.fromLTRB(size.width * .5, size.height * .5 - stroke / 2, size.width * .985, size.height * .5 + stroke / 2), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant _GoogleMarkPainter oldDelegate) => false;
}
