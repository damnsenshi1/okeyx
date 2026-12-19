import 'dart:async';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import '../../core/api_endpoint.dart';

String? catalogUrl(dynamic name) {
  if (name is! String ||
      !RegExp(r'^[a-f0-9]{64}\.(png|gif|wav)$').hasMatch(name))
    return null;
  return Uri.parse(
    ApiEndpoint.baseUrl,
  ).replace(path: '/api/phase4/media/$name').toString();
}

class CatalogPreview extends StatefulWidget {
  const CatalogPreview({
    super.key,
    required this.item,
    required this.height,
    required this.fallback,
  });
  final Map<String, dynamic> item;
  final double height;
  final Widget fallback;
  @override
  State<CatalogPreview> createState() => _CatalogPreviewState();
}

class _CatalogPreviewState extends State<CatalogPreview> {
  AudioPlayer? player;
  @override
  void dispose() {
    unawaited(player?.dispose());
    super.dispose();
  }

  @override
  void didUpdateWidget(CatalogPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item['audio_media'] != widget.item['audio_media']) {
      unawaited(player?.dispose());
      player = null;
    }
  }

  Future<void> listen(String url) async {
    try {
      final p = player ??= AudioPlayer();
      if (p.state == PlayerState.playing) {
        await p.stop();
        return;
      }
      await p.play(UrlSource(url));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Önizleme sesi açılamadı.')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final img = catalogUrl(widget.item['image_media']);
    final gif = catalogUrl(widget.item['animation_media']);
    final sound = catalogUrl(widget.item['audio_media']);
    final source = MediaQuery.disableAnimationsOf(context) ? img : gif ?? img;
    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (source != null)
            Image.network(
              source,
              fit: BoxFit.contain,
              cacheWidth: 256,
              errorBuilder: (_, e, s) => const Icon(
                Icons.broken_image_outlined,
                semanticLabel: 'Medya bulunamadı',
              ),
            )
          else
            widget.fallback,
          if (sound != null)
            Align(
              alignment: Alignment.bottomRight,
              child: IconButton.filledTonal(
                tooltip: 'Sesi dinle veya durdur',
                onPressed: () => listen(sound),
                icon: const Icon(Icons.volume_up, size: 18),
              ),
            ),
        ],
      ),
    );
  }
}

class CatalogEditor extends StatefulWidget {
  const CatalogEditor({
    super.key,
    required this.item,
    required this.pick,
    required this.refresh,
  });
  final Map<String, dynamic> item;
  final Future<String?> Function(String) pick;
  final VoidCallback refresh;
  @override
  State<CatalogEditor> createState() => _CatalogEditorState();
}

class _CatalogEditorState extends State<CatalogEditor> {
  String status = '';
  bool busy = false;
  Future<void> upload(String kind) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Önizleme yükle'),
        content: const Text(
          'Seçilen dosya sunucuda bağlantıyla erişilebilir olur. Yalnızca yayımlama hakkınız olan ürün medyasını seçin. Ürünü ayrıca kaydedin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Dosya seç'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      busy = true;
      status = '';
    });
    try {
      final id = await widget.pick(kind);
      if (!mounted || id == null) return;
      widget.item['${kind}_media'] = id;
      status = 'Yüklendi. Ürünü kaydedin.';
      widget.refresh();
    } catch (_) {
      status = 'Yüklenemedi. Depolamayı, biçimi ve boyutu kontrol edin.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Text(
        'En çok 1 MB • 512 px • GIF 2–40 kare • WAV 16 bit en çok 5 sn',
        style: TextStyle(fontSize: 11),
      ),
      for (final e in {
        'image': 'PNG',
        'animation': 'GIF',
        'audio': 'WAV',
      }.entries)
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: busy ? null : () => upload(e.key),
                child: Text('${e.value} yükle'),
              ),
            ),
            if (widget.item['${e.key}_media'] != null)
              IconButton(
                tooltip: 'Üründen kaldır',
                onPressed: busy
                    ? null
                    : () {
                        widget.item['${e.key}_media'] = null;
                        widget.refresh();
                      },
                icon: const Icon(Icons.close, size: 16),
              ),
          ],
        ),
      if (busy) const LinearProgressIndicator(),
      if (status.isNotEmpty) Text(status, style: const TextStyle(fontSize: 11)),
    ],
  );
}
