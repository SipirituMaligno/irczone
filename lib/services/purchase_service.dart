import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform.dart';

/// One-time "lifetime multi-network" unlock. Set the price to £5.00 in
/// App Store Connect and Play Console for this product id.
const kMultiNetProductId = 'irczone_multinet_lifetime';

class PurchaseService extends ChangeNotifier {
  // Only touched on iPhone, iPad and Mac (never on Linux).
  InAppPurchase get _iap => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  bool unlocked = false;
  bool storeAvailable = false;
  ProductDetails? product;
  String? message;

  Future<void> init() async {
    if (Plat.freeForAll) {
      // Linux: free for every network, no store.
      unlocked = true;
      notifyListeners();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    unlocked = prefs.getBool('unlocked') ?? false;
    storeAvailable = await _iap.isAvailable();
    if (!storeAvailable) {
      notifyListeners();
      return;
    }
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    final r = await _iap.queryProductDetails({kMultiNetProductId});
    if (r.productDetails.isNotEmpty) product = r.productDetails.first;
    notifyListeners();
    // Silently restore on startup so reinstalls / new devices unlock.
    await _iap.restorePurchases();
  }

  String get priceLabel => product?.price ?? '£5.00';

  Future<void> buy() async {
    if (Plat.freeForAll) return;
    message = null;
    if (product == null) {
      message = 'Store unavailable right now. Please try again later.';
      notifyListeners();
      return;
    }
    await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product!));
  }

  Future<void> restore() async {
    if (Plat.freeForAll) return;
    message = null;
    await _iap.restorePurchases();
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != kMultiNetProductId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          // NOTE: for production, verify the receipt server-side.
          await _setUnlocked(true);
          break;
        case PurchaseStatus.error:
          message = p.error?.message ?? 'Purchase failed.';
          notifyListeners();
          break;
        default:
          break;
      }
      if (p.pendingCompletePurchase) await _iap.completePurchase(p);
    }
  }

  Future<void> _setUnlocked(bool v) async {
    unlocked = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('unlocked', v);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
