import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../net/json_file.dart';

/// Holmstead Plus: one purchase that unlocks themes, your own colors, the
/// map maker and the shared map library. Sold through Google Play (and the
/// App Store), remembered on the phone, and restored from the store.
class Plus extends ChangeNotifier {
  Plus._();
  static final instance = Plus._();

  /// The product's ID. Create a one-time product with exactly this ID in Play
  /// Console (and App Store Connect).
  static const productId = 'holmstead_plus';

  static const _file = JsonFile('hexlands_plus.json');

  bool _owned = false;

  /// Lets tests (and screenshots) see everything unlocked.
  @visibleForTesting
  set ownedForTests(bool v) {
    _owned = v;
    notifyListeners();
  }

  bool get owned => _owned || _tester;

  /// Unlocked with a tester code instead of a purchase (direct builds only,
  /// never the Play Store one). Can't share maps: that needs a real purchase.
  bool _tester = false;
  bool get tester => _tester;

  /// Builds from the Play Store unlock Plus only by buying it.
  static bool get testerCodesAllowed => const String.fromEnvironment('STORE') != 'play';

  /// Checks of the tester codes (the codes themselves aren't kept here).
  static const _testerHashes = {
    'e6fd7c7bf4dd9eaf9716b248277deb6acfd8e8f0ad91d983141f1415e4b834cb',
    'fd1c4b6a9c20aa2ec1cb0c19ab9304e7a59dade7f13816729c070bb33eca0915',
    '15a9712f44f7381ffcadc39336b252b77c5c09b6e3405e7fbb1af3901c80fb8e', // Mac tester (Dec 2026)
  };

  /// Tries a tester code. True if it unlocked Plus on this phone.
  Future<bool> redeemTesterCode(String code) async {
    if (!testerCodesAllowed) return false;
    final hash = sha256.convert(utf8.encode(code.trim().toUpperCase())).toString();
    if (!_testerHashes.contains(hash)) return false;
    _tester = true;
    await _file.update({'tester': true});
    notifyListeners();
    return true;
  }

  /// Turns a tester unlock off again (to see the app as a new player would).
  Future<void> dropTesterUnlock() async {
    _tester = false;
    await _file.update({'tester': false});
    notifyListeners();
  }

  /// The picture effect this player chose (see PlusEffect); null when they
  /// don't have Plus.
  String _effect = 'orbit';
  String? get effect => owned ? _effect : null;

  Future<void> setEffect(String id) async {
    _effect = id;
    notifyListeners();
    await _file.update({'effect': id});
  }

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
      _tester = testerCodesAllowed && saved['tester'] == true;
      if (saved['effect'] is String) _effect = saved['effect'] as String;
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
          await _file.update({'owned': true, 'token': purchaseToken});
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
