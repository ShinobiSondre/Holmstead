import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../net/json_file.dart';

/// Hexlands Plus: one purchase that unlocks themes, your own colors, the
/// map maker and the shared map library. Sold through Google Play (and the
/// App Store), remembered on the phone, and restored from the store.
class Plus extends ChangeNotifier {
  Plus._();
  static final instance = Plus._();

  /// The product's ID. Create a one-time product with exactly this ID in Play
  /// Console (and App Store Connect).
  static const productId = 'hexlands_plus';

  static const _file = JsonFile('hexlands_plus.json');

  bool _owned = false;

  /// Lets tests (and screenshots) see everything unlocked.
  @visibleForTesting
  set ownedForTests(bool v) {
    _owned = v;
    notifyListeners();
  }

  bool get owned => _owned;

  /// The store's proof of purchase, used when uploading maps.
  String? purchaseToken;

  /// The price as the store shows it (in the player's own currency), once loaded.
  String? price;

  /// Whether buying is possible here (a store is installed and has the product).
  bool available = false;

  /// What went wrong last, for the Plus screen.
  String? error;
  bool busy = false;

  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _product;

  static bool get _storePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  Future<void> start() async {
    final saved = await _file.load();
    if (saved != null) {
      _owned = saved['owned'] == true;
      purchaseToken = saved['token'] as String?;
      notifyListeners();
    }
    if (!_storePlatform) return;
    try {
      final iap = InAppPurchase.instance;
      _sub ??= iap.purchaseStream.listen(_onPurchases, onError: (Object e) {
        error = '$e';
        busy = false;
        notifyListeners();
      });
      available = await iap.isAvailable();
      if (!available) return notifyListeners();
      final res = await iap.queryProductDetails({productId});
      _product = res.productDetails.where((p) => p.id == productId).firstOrNull;
      price = _product?.price;
      available = _product != null;
      notifyListeners();
      // Quietly pick up a purchase made on another phone or before a reinstall.
      if (!_owned) await iap.restorePurchases();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> buy() async {
    final product = _product;
    if (product == null) {
      error = 'The store is not available right now.';
      return notifyListeners();
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));
    } catch (e) {
      busy = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> restore() async {
    if (!_storePlatform) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await InAppPurchase.instance.restorePurchases();
    } catch (e) {
      error = '$e';
    }
    // Restores that find nothing don't call back; stop spinning after a bit.
    Timer(const Duration(seconds: 6), () {
      busy = false;
      notifyListeners();
    });
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != productId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _owned = true;
          purchaseToken = p.verificationData.serverVerificationData;
          await _file.save({'owned': true, 'token': purchaseToken});
          busy = false;
        case PurchaseStatus.error:
          error = p.error?.message ?? 'The purchase did not go through.';
          busy = false;
        case PurchaseStatus.canceled:
          busy = false;
        case PurchaseStatus.pending:
          break;
      }
      // Purchases must be acknowledged, or Google refunds them after 3 days.
      if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
    }
    notifyListeners();
  }
}
