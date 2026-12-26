// Masa kur (sahibin onayladığı tasarım, 26.12.2026): bütün seçenekler tek
// ekranda; solda kurulacak masa canlı görünür. Yalnız seçimleri toplar, odayı
// çağıran kurar (oda kurma ve bekleme akışı değişmez).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../widgets/fee_picker.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_kit.dart';

class TableSetup {
  const TableSetup({
    this.name = '',
    this.variant = 'non_fold',
    this.turbo = false,
    this.teamMode = 'solo',
    this.assisted = true,
    this.rounds = 1,
    this.entryFee = 5000,
    this.turnSeconds = 35,
    this.password = '',
    this.botFill = false,
    this.autoStart = false,
  });

  final String name;

  /// non_fold (katlamasız) • fold (katlamalı) • duz (Klasik Okey)
  final String variant;
  final bool turbo;
  final String teamMode;
  final bool assisted;
  final int rounds;
  final int entryFee;
  final int turnSeconds;
  final String password;
  final bool botFill;
  final bool autoStart;
}

class CreateTableScreen extends StatefulWidget {
  const CreateTableScreen({super.key, required this.initial, required this.playerName, required this.balance, required this.avatar});
  final TableSetup initial;
  final String playerName;
  final int balance;

  /// Oyuncunun çerçeveli avatarı (54 px kutuya sığar).
  final Widget avatar;

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  late String _variant = widget.initial.variant;
  late String _ruleVariant = widget.initial.variant == 'duz' ? 'non_fold' : widget.initial.variant;
  late bool _turbo = widget.initial.turbo && widget.initial.variant != 'duz';
  late String _team = widget.initial.teamMode;
  late bool _assisted = widget.initial.assisted;
  late int _rounds = widget.initial.rounds;
  late int _fee = widget.initial.entryFee;
  late int _seconds = widget.initial.turnSeconds;
  late bool _botFill = widget.initial.botFill;
  late bool _autoStart = widget.initial.autoStart;
  late String _name = widget.initial.name;
  bool _locked = false;
  bool _passwordMissing = false;
  final _password = TextEditingController();

  static const _fees = [...OkxFeePicker.low, ...OkxFeePicker.high];

  bool get _classic => _variant == 'duz';
  int get _required => _turbo ? _fee * 10 : _fee;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _stepFee(int direction) {
    final next = direction > 0 ? _fees.where((f) => f > _fee) : _fees.reversed.where((f) => f < _fee);
    if (next.isNotEmpty) setState(() => _fee = next.first);
  }

  Future<void> _pickFee() async {
    final picked = await showOkxFeeSheet(context, value: _fee, turbo: _turbo, balance: widget.balance);
    if (picked != null && mounted) setState(() => _fee = picked);
  }

  Future<void> _editName() async {
    final controller = TextEditingController(text: _name);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Night.field,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0x66E7BE70))),
        title: const Text('Masa adı', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Night.text)),
        content: TextField(controller: controller, autofocus: true, maxLength: 24, style: const TextStyle(fontWeight: FontWeight.w700, color: Night.text), onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç', style: TextStyle(color: Night.muted, fontWeight: FontWeight.w700))),
          NightButton(label: 'Tamam', style: NightButtonStyle.gold, height: 42, onTap: () => Navigator.pop(context, controller.text)),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (value != null && mounted) setState(() => _name = value.trim());
  }

  void _submit() {
    if (_locked && _password.text.trim().isEmpty) {
      setState(() => _passwordMissing = true);
      return;
    }
    Navigator.pop(
      context,
      TableSetup(
        name: _name.isEmpty ? '${widget.playerName} Masası' : _name,
        variant: _variant,
        turbo: _turbo,
        teamMode: _team,
        assisted: _assisted,
        rounds: _rounds,
        entryFee: _fee,
        turnSeconds: _seconds,
        password: _locked ? _password.text : '',
        botFill: _botFill,
        autoStart: _autoStart,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Night.base,
        body: NightScene(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, c) {
              final tall = c.maxHeight >= 480;
              final side = (c.maxWidth * .39).clamp(236.0, 420.0).toDouble();
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: c.maxWidth < 700 ? 10 : 18, vertical: tall ? 18 : 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(width: side, child: _left()),
                  SizedBox(width: c.maxWidth < 700 ? 10 : 16),
                  Expanded(child: NightPanel(child: _options())),
                ]),
              );
            }),
          ),
        ),
      );

  // ───────────── Sol: kurulacak masa ─────────────

  Widget _left() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        NightHeader(title: 'Masa kur', onBack: () => Navigator.pop(context)),
        Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: _tablePreview()))),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            _chip(_name.isEmpty ? '${widget.playerName} Masası' : _name, Icons.edit_outlined, _editName),
            const SizedBox(width: 8),
            _chip(_locked ? 'Şifreli' : 'Herkese açık', _locked ? Icons.lock_outline_rounded : Icons.lock_open_rounded, () => setState(() {
                  _locked = !_locked;
                  _passwordMissing = false;
                })),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 54,
          child: Row(children: [
            Expanded(flex: 46, child: _feeBox()),
            const SizedBox(width: 10),
            Expanded(flex: 54, child: NightButton(label: 'Masayı kur', style: NightButtonStyle.gold, height: 54, fontSize: 17, onTap: _submit)),
          ]),
        ),
      ]);

  Widget _tablePreview() {
    final enough = widget.balance >= _required;
    final pool = _required * 4;
    return SizedBox(
      width: 340,
      height: 226,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 76,
          top: 70,
          width: 188,
          height: 100,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(54),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7D4A22), Color(0xFF3C1F0B)]),
              border: Border.all(color: const Color(0xFFD9A552), width: 2),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 12))],
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(48),
                child: Stack(fit: StackFit.expand, children: [
                  const OkxFelt(photo: true),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(enough ? 'Ödül havuzu' : 'Bakiyen yetmiyor', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: enough ? Night.text : const Color(0xFFFFAAA1))),
                        Text(enough ? _full(pool) : '${okxShort(_required - widget.balance)} eksik', style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 25, height: 1.15, color: Color(0xFFFFE3A3))),
                        Text(_summary(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Night.text)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Positioned(left: 125, top: 0, child: _seat()),
        Positioned(left: -8, top: 84, child: _seat()),
        Positioned(right: -8, top: 84, child: _seat()),
        Positioned(
          left: 110,
          width: 120,
          top: 144,
          child: Column(children: [
            SizedBox(width: 54, height: 54, child: Center(child: widget.avatar)),
            const SizedBox(height: 2),
            Text(widget.playerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _seatText),
          ]),
        ),
      ]),
    );
  }

  static const _seatText = TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w800, color: Night.text, shadows: [Shadow(color: Colors.black, blurRadius: 5)]);

  /// Boş koltuk: dokununca boş yerler botla dolacak / arkadaşlara kalacak.
  Widget _seat() => Semantics(
        button: true,
        label: _botFill ? 'Bot koltuğu' : 'Boş koltuk',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _botFill = !_botFill),
          child: SizedBox(
            width: 90,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xD9041026), border: Border.all(color: Night.gold, width: 2)),
                child: _botFill
                    ? Padding(padding: const EdgeInsets.all(7), child: Image.asset('assets/okx/icons/bot.webp', errorBuilder: (_, __, ___) => const Icon(Icons.smart_toy_outlined, color: Night.goldText)))
                    : const Icon(Icons.add_rounded, size: 26, color: Night.goldText),
              ),
              const SizedBox(height: 2),
              Text(_botFill ? 'Bot' : 'Boş', style: _seatText),
            ]),
          ),
        ),
      );

  Widget _chip(String text, IconData icon, VoidCallback onTap) => Semantics(
        button: true,
        child: Material(
          color: const Color(0xCC041026),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0x73E7BE70))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150), child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Night.text))),
                const SizedBox(width: 7),
                Icon(icon, size: 16, color: Night.gold),
              ]),
            ),
          ),
        ),
      );

  Widget _feeBox() {
    Widget step(IconData icon, int direction, String label) {
      final can = direction > 0 ? _fee < _fees.last : _fee > _fees.first;
      return Semantics(
        button: true,
        label: label,
        child: InkWell(onTap: can ? () => _stepFee(direction) : null, child: SizedBox(width: 38, height: double.infinity, child: Icon(icon, size: 22, color: can ? Night.goldText : Night.off))),
      );
    }

    return Material(
      color: const Color(0xE0041026),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0x80E7BE70), width: 1.4)),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        step(Icons.remove_rounded, -1, 'Girişi azalt'),
        Expanded(
          child: InkWell(
            onTap: _pickFee,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(_turbo ? 'Giriş ×10' : 'Giriş', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Night.muted)),
                Text(okxShort(_fee), style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w800, color: Night.text)),
              ]),
            ),
          ),
        ),
        step(Icons.add_rounded, 1, 'Girişi artır'),
      ]),
    );
  }

  // ───────────── Sağ: kurallar ─────────────

  Widget _options() => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0, c.maxHeight - 20)),
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: _gameCard('101 Okey', 'Seri ve çift aç', 'sq_101', const [Color(0xFFA3161C), Color(0xFF4C060B)], !_classic, () => setState(() => _variant = _ruleVariant)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _gameCard('Klasik Okey', '14 taşı diz, bitir', 'sq_klasik', const [Color(0xFF127049), Color(0xFF04301F)], _classic, () => setState(() {
                        _variant = 'duz';
                        _turbo = false;
                      })),
                ),
              ]),
              if (!_classic)
                _pair(
                  _group('Katlama', NightSegment<String>(options: const [('non_fold', 'Katlamasız'), ('fold', 'Katlamalı')], selected: _variant, onChanged: (v) => setState(() => _variant = _ruleVariant = v))),
                  _group('Hız', NightSegment<bool>(options: const [(false, 'Normal'), (true, 'Turbo ×10')], selected: _turbo, onChanged: (v) => setState(() => _turbo = v))),
                ),
              _pair(
                _group('El sayısı', NightSegment<int>(options: const [(1, '1 El'), (2, '2 El'), (3, '3 El')], selected: _rounds, onChanged: (v) => setState(() => _rounds = v))),
                _group('Hamle süresi', NightSegment<int>(options: const [(20, '20 sn'), (35, '35 sn'), (45, '45 sn')], selected: _seconds, onChanged: (v) => setState(() => _seconds = v))),
              ),
              _pair(
                _group('Oyuncular', NightSegment<String>(options: const [('solo', 'Tekli'), ('paired', 'Eşli')], selected: _team, onChanged: (v) => setState(() => _team = v))),
                _group('Yardım', NightSegment<bool>(options: const [(true, 'Yardımlı'), (false, 'Yardımsız')], selected: _assisted, onChanged: (v) => setState(() => _assisted = v))),
              ),
              if (_locked) _passwordField(),
              NightColumns(minWidth: 180, gap: 18, children: [
                NightRow(title: 'Botla doldur', detail: 'Boş koltuklara bot oturur', line: false, minHeight: 48, onTap: () => setState(() => _botFill = !_botFill), trailing: NightSwitch(value: _botFill, onChanged: (v) => setState(() => _botFill = v))),
                NightRow(title: 'Otomatik başlat', detail: 'Herkes hazır olunca', line: false, minHeight: 48, onTap: () => setState(() => _autoStart = !_autoStart), trailing: NightSwitch(value: _autoStart, onChanged: (v) => setState(() => _autoStart = v))),
              ]),
            ]),
          ),
        ),
      );

  Widget _pair(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(top: 7), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 18), Expanded(child: b)]));

  Widget _group(String title, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w800, color: Night.gold)),
        const SizedBox(height: 3),
        child,
      ]);

  Widget _gameCard(String title, String detail, String art, List<Color> colors, bool selected, VoidCallback onTap) => Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 160),
            opacity: selected ? 1 : .55,
            child: Container(
              height: 62,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
                border: Border.all(color: selected ? const Color(0xFFF6D28A) : const Color(0x00F6D28A), width: 2),
                boxShadow: selected ? const [BoxShadow(color: Color(0x47F0BE64), blurRadius: 18)] : null,
              ),
              child: Row(children: [
                Image.asset('assets/okx/cards/$art.webp', height: 50, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                const SizedBox(width: 9),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 19, height: 1.15, color: Night.text)),
                      Text(detail, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFF0E2D2))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _passwordField() => Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(children: [
          Expanded(
            flex: 6,
            child: TextField(
              controller: _password,
              obscureText: true,
              maxLength: 24,
              onChanged: (_) {
                if (_passwordMissing) setState(() => _passwordMissing = false);
              },
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Night.text),
              decoration: InputDecoration(
                hintText: 'Masa şifresi',
                hintStyle: const TextStyle(color: Night.muted, fontWeight: FontWeight.w600),
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: Night.field,
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19, color: Night.gold),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: _passwordMissing ? const Color(0xFFC9544B) : const Color(0x80E7BE70), width: 1.4)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Night.gold, width: 1.6)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 5,
            child: Text(
              _passwordMissing ? 'Şifreli masa için bir şifre yaz.' : 'Davet ettiğin arkadaşların şifre girmeden katılır.',
              style: TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w600, color: _passwordMissing ? const Color(0xFFFFAAA1) : Night.muted),
            ),
          ),
        ]),
      );

  String _summary() => '${_classic ? 'Klasik' : (_variant == 'fold' ? 'Katlamalı' : 'Katlamasız')}, ${_turbo ? 'turbo, ' : ''}$_rounds el';

  static String _full(int value) => '$value'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
}
