import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/phase4/catalog_media.dart';

void main() {
  test('only catalog object names can build media URLs', () {
    for (final bad in [
      null,
      'http://abc.com/a.png',
      '../a.png',
      'a' * 64 + '.exe',
    ]) {
      expect(catalogUrl(bad), isNull);
    }
    for (final ext in ['png', 'gif', 'wav']) {
      final key = '${'a' * 64}.$ext';
      expect(catalogUrl(key), endsWith('/api/phase4/media/$key'));
    }
  });
  testWidgets(
    'catalog pick requires consent, attach and remove update the draft',
    (t) async {
      final data = <String, dynamic>{};
      int picks = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (c, set) => CatalogEditor(
                item: data,
                pick: (kind) async {
                  picks++;
                  return '${'a' * 64}.png';
                },
                refresh: () => set(() {}),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('PNG yükle');
      await tap('Vazgeç');
      expect(picks, 0);
      await tap('PNG yükle');
      await tap('Dosya seç');
      expect(picks, 1);
      expect(data['image_media'], endsWith('.png'));
      await t.tap(find.byTooltip('Üründen kaldır'));
      await t.pumpAndSettle();
      expect(data['image_media'], isNull);
    },
  );
}
