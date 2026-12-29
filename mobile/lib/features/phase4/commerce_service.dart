import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CommerceResult {
  final bool ok;
  final String message;
  final Map<String, dynamic> data;
  const CommerceResult(this.ok, this.message, [this.data = const {}]);
}

class CommerceService {
  CommerceService({InAppPurchase? store}) : _store = store;
  final InAppPurchase? _store;
  late final InAppPurchase _iap = _store ?? InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  final Map<String, ProductDetails> _products = {};
  final Set<String> _consumableProductIds = {};
  void Function(Map<String, dynamic>)? onVerified;
  void Function(String)? onStatus;
  VoidCallback? onProductsChanged;
  String? obfuscatedAccountId;
  /// Fiyatlar gelmediyse Google'ın verdiği sebep; hepsi geldiyse boş.
  String priceProblem = '';
  /// Oyun sunucusu doğrulaması (cüzdan orada tutulur). Verilmezse eski Supabase fonksiyonuna düşer.
  Future<Map<String, dynamic>> Function(String productId, String purchaseToken)? serverVerify;

  Future<void> initialize({
    void Function(Map<String, dynamic>)? onVerified,
    void Function(String)? onStatus,
    VoidCallback? onProductsChanged,
  }) async {
    this.onVerified = onVerified;
    this.onStatus = onStatus;
    this.onProductsChanged = onProductsChanged;
    _subscription ??= _iap.purchaseStream.listen(
      _handlePurchases,
      onError: (Object error) => onStatus?.call('Satın alma akışı: $error'),
    );
  }

  Future<Map<String, ProductDetails>> loadProducts(
    Iterable<String> ids, {
    Iterable<String> consumableIds = const [],
  }) async {
    final clean = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    _consumableProductIds.addAll(consumableIds.map((e) => e.trim()).where((e) => e.isNotEmpty));
    if (clean.isEmpty) return _products;
    if (!await _iap.isAvailable()) {
      priceProblem = 'Google Play ödeme servisine bağlanılamadı.';
      onStatus?.call('Google Play satın alma servisi bu cihazda kullanılamıyor.');
      return _products;
    }
    final details = <ProductDetails>[];
    var error = '';
    try {
      final response = await _iap.queryProductDetails(clean);
      details.addAll(response.productDetails);
      if (response.error != null) error = '${response.error!.code} ${response.error!.message}'.trim();
    } catch (_) {
      // Tek bozuk ürün bütün mağazayı boşaltmasın: ürünler tek tek sorulur.
      for (final id in clean) {
        try {
          details.addAll((await _iap.queryProductDetails({id})).productDetails);
        } catch (e) {
          error = '$id: $e';
        }
      }
    }
    for (final product in details) {
      _products[product.id] = product;
    }
    final missing = clean.where((id) => !_products.containsKey(id)).length;
    priceProblem = error.isNotEmpty
        ? 'Google Play: ${error.length > 90 ? error.substring(0, 90) : error}'
        : missing == clean.length
            ? 'Google Play henüz hiçbir ürünü göndermedi.'
            : '';
    onProductsChanged?.call();
    return Map.unmodifiable(_products);
  }

  ProductDetails? product(String sku) => _products[sku];

  Future<CommerceResult> buy(String sku, {required bool consumable}) async {
    final product = _products[sku];
    if (product == null) {
      return const CommerceResult(false, 'Ürün Google Play test kanalında bulunamadı.');
    }
    if (consumable) _consumableProductIds.add(sku);
    final param = PurchaseParam(productDetails: product, applicationUserName: obfuscatedAccountId);
    final started = consumable
        // Keep the Play token available until the game server grants the item.
        // A network/server failure must leave the purchase retryable.
        ? await _iap.buyConsumable(purchaseParam: param, autoConsume: false)
        : await _iap.buyNonConsumable(purchaseParam: param);
    return CommerceResult(started, started ? 'Google Play açıldı.' : 'Satın alma başlatılamadı.');
  }

  Future<void> restore() => _iap.restorePurchases(applicationUserName: obfuscatedAccountId);

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.status == PurchaseStatus.pending) {
        onStatus?.call('Satın alma onayı bekleniyor…');
        continue;
      }
      if (purchase.status == PurchaseStatus.error) {
        onStatus?.call(purchase.error?.message ?? 'Satın alma başarısız.');
        continue;
      }
      if (purchase.status == PurchaseStatus.canceled) {
        onStatus?.call('Satın alma iptal edildi.');
        continue;
      }
      if (purchase.status == PurchaseStatus.purchased || purchase.status == PurchaseStatus.restored) {
        final verified = await _verifyOnServer(purchase);
        if (!verified.ok) {
          onStatus?.call(verified.message);
          continue;
        }
        if (_consumableProductIds.contains(purchase.productID)) {
          try {
            final addition = _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
            await addition.consumePurchase(purchase);
          } catch (error) {
            // Server verification is idempotent. Keep the purchase event retryable
            // and do not complete it until Play confirms consumption.
            onStatus?.call('Satın alma doğrulandı; Google Play tüketimi yeniden denenecek: $error');
            continue;
          }
        }
        onVerified?.call(verified.data);
        if (purchase.pendingCompletePurchase) {
          await _iap.completePurchase(purchase);
        }
      }
    }
  }

  Future<CommerceResult> _verifyOnServer(PurchaseDetails purchase) async {
    try {
      final verify = serverVerify;
      if (verify != null) {
        final data = await verify(purchase.productID, purchase.verificationData.serverVerificationData);
        if (data['ok'] != true) {
          return CommerceResult(false, '${data['code'] ?? 'Satın alma sunucuda doğrulanamadı.'}', data);
        }
        return CommerceResult(true, 'Satın alma doğrulandı.', data);
      }
      final client = Supabase.instance.client;
      if (client.auth.currentUser == null) {
        return const CommerceResult(false, 'Satın alma için hesabını bağlamalısın.');
      }
      final response = await client.functions.invoke(
        'okeyx-play-verify',
        body: {
          'product_id': purchase.productID,
          'purchase_token': purchase.verificationData.serverVerificationData,
          'purchase_id': purchase.purchaseID,
          'source': 'flutter_google_play',
        },
      );
      final raw = response.data;
      final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (response.status < 200 || response.status >= 300 || data['ok'] != true) {
        return CommerceResult(false, '${data['code'] ?? 'Satın alma sunucuda doğrulanamadı.'}', data);
      }
      return CommerceResult(true, 'Satın alma doğrulandı.', data);
    } catch (error) {
      return CommerceResult(false, 'Satın alma doğrulama hatası: $error');
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    onProductsChanged = null;
  }
}
