import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:okeyx_mobile/features/phase4/commerce_service.dart';

ProductDetails _p(String id) => ProductDetails(id: id, title: id, description: '', price: '₺1', rawPrice: 1, currencyCode: 'TRY');

class _Store implements InAppPurchase {
  _Store({this.broken = const {}, this.known = const {}, this.available = true});
  final Set<String> broken, known;
  final bool available;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async {
    if (ids.any(broken.contains)) throw TypeError();
    return ProductDetailsResponse(productDetails: [for (final i in ids.where(known.contains)) _p(i)], notFoundIDs: ids.where((i) => !known.contains(i)).toList());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('tek bozuk ürün öbürlerinin fiyatını gizlemez', () async {
    final c = CommerceService(store: _Store(broken: {'pass'}, known: {'gold', 'elite'}));
    await c.loadProducts(['gold', 'pass', 'elite']);
    expect(c.product('gold')?.price, '₺1');
    expect(c.product('elite'), isNotNull);
    expect(c.product('pass'), isNull);
    expect(c.priceProblem, contains('pass'));
  });
  test('hiç ürün gelmezse sebebi yazılır, gelince silinir', () async {
    final c = CommerceService(store: _Store());
    await c.loadProducts(['gold']);
    expect(c.priceProblem, contains('göndermedi'));
    final off = CommerceService(store: _Store(available: false));
    await off.loadProducts(['gold']);
    expect(off.priceProblem, contains('bağlanılamadı'));
    final ok = CommerceService(store: _Store(known: {'gold'}));
    await ok.loadProducts(['gold', 'kozmetik']);
    expect(ok.priceProblem, isEmpty);
  });
}
