import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/data/demo_data_service.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../../core/domain/entities/vendor.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/app_settings_service.dart';
import '../../data/models/vendor_data_model.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../customer/presentation/providers/customer_providers.dart';

// ── Vendor Profile ─────────────────────────────────────────────────────────────

final myVendorProfileProvider = FutureProvider<Vendor?>((ref) async {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid ??
      (Firebase.apps.isNotEmpty
          ? ref.read(firebaseAuthProvider).currentUser?.uid
          : null);
  if (userId != null && Firebase.apps.isNotEmpty) {
    try {
      final db = ref.watch(firebaseDatabaseProvider);
      final snapshot = await db.ref('vendors/$userId').get();
      if (snapshot.exists && snapshot.value is Map) {
        final map = Map<String, dynamic>.from(snapshot.value as Map);
        map['id'] ??= userId;
        return VendorDataModel.fromJson(map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }
  if (kDebugMode && AppConfig.enableDemoAuth) {
    return ref.watch(demoDataServiceProvider).vendors.first;
  }
  return null;
});

// ── Vendor Orders ──────────────────────────────────────────────────────────────

class VendorOrder {
  VendorOrder({
    required this.id,
    required this.status,
    required this.totalAmount,
    required this.paymentMethod,
    required this.createdAt,
    this.customerName,
    this.deliveryAddress,
    this.items = const [],
    this.orderNumber,
    this.paymentStatus = 'pending',
    this.paymentReference,
    this.deliveryType = 'delivery',
    this.deliveryFee = 0.0,
    this.subtotal = 0.0,
    this.vendorId,
    this.cancelReason,
  });

  final String id;
  String status;
  final double totalAmount;
  final String paymentMethod;
  final DateTime createdAt;
  final String? customerName;
  final String? deliveryAddress;
  final List<Map<String, dynamic>> items;
  final String? orderNumber;
  final String paymentStatus;
  final String? paymentReference;
  final String deliveryType;
  final double deliveryFee;
  final double subtotal;
  final String? vendorId;
  final String? cancelReason;

  static String? _formatAddress(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) return raw;
    if (raw is Map) {
      return [
        raw['label']?.toString(),
        raw['governorate']?.toString(),
        raw['area']?.toString(),
        (raw['street'] ?? raw['street_address'])?.toString(),
      ].where((s) => s != null && s.trim().isNotEmpty).join(' - ');
    }
    return raw.toString();
  }

  factory VendorOrder.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] ?? json['order_items'];
    final itemsList = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : (rawItems is Map
            ? rawItems.values
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[]);

    return VendorOrder(
      id: json['id']?.toString() ?? '',
      orderNumber: json['order_number']?.toString(),
      status: json['status']?.toString() ??
          json['order_status']?.toString() ??
          'pending',
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ??
          (json['total_amount'] as num?)?.toDouble() ??
          0.0,
      deliveryFee: (json['delivery_fee'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: json['payment_method']?.toString() ?? 'cash_on_delivery',
      paymentStatus: json['payment_status']?.toString() ?? 'pending',
      paymentReference: json['payment_reference']?.toString(),
      deliveryType: json['delivery_type']?.toString() ?? 'delivery',
      vendorId: json['vendor_id']?.toString(),
      cancelReason: json['cancel_reason']?.toString(),
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      customerName: (json['profiles'] is Map
              ? (json['profiles'] as Map)['full_name']?.toString()
              : null) ??
          json['customer_name']?.toString(),
      deliveryAddress: _formatAddress(json['delivery_address']),
      items: itemsList,
    );
  }

  /// Calculates this vendor's share inside single-vendor or multi-vendor orders.
  double subtotalForVendor(String vendorUid) {
    final ownItems = items.where((i) =>
        (i['vendor_id'] == null || i['vendor_id'].toString() == vendorUid));
    if (ownItems.isEmpty) return subtotal;
    return ownItems.fold(0.0, (sum, i) {
      final lineTotal = (i['total_price'] as num?)?.toDouble() ??
          (((i['unit_price'] as num?)?.toDouble() ?? 0.0) *
              ((i['quantity'] as num?)?.toInt() ?? 1));
      return sum + lineTotal;
    });
  }
}

final vendorOrdersListProvider = StreamProvider<List<VendorOrder>>((ref) {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid ??
      (Firebase.apps.isNotEmpty
          ? ref.read(firebaseAuthProvider).currentUser?.uid
          : null);

  if (userId == null || Firebase.apps.isEmpty) {
    if (kDebugMode && AppConfig.enableDemoAuth) {
      return Stream.value(ref.watch(demoDataServiceProvider).vendorOrders);
    }
    return Stream.value(const []);
  }

  final db = ref.watch(firebaseDatabaseProvider);
  final controller = StreamController<List<VendorOrder>>();
  final primaryMap = <String, VendorOrder>{};
  final secondaryMap = <String, VendorOrder>{};
  final secondarySubs = <String, StreamSubscription<DatabaseEvent>>{};

  void emitMerged() {
    if (controller.isClosed) return;
    final merged = <String, VendorOrder>{...secondaryMap, ...primaryMap};
    final result = merged.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    controller.add(result);
  }

  final subPrimary = db
      .ref('orders')
      .orderByChild('vendor_id')
      .equalTo(userId)
      .onValue
      .listen(
    (event) {
      primaryMap.clear();
      final val = event.snapshot.value;
      if (val is Map) {
        for (final e in val.entries) {
          if (e.value is! Map) continue;
          final map = Map<String, dynamic>.from(e.value as Map);
          map['id'] ??= e.key.toString();
          primaryMap[map['id'].toString()] = VendorOrder.fromJson(map);
        }
      }
      emitMerged();
    },
    onError: (Object e) {
      debugPrint('[VendorOrdersList] Primary query error: $e');
      emitMerged();
    },
  );

  final subIndex = db.ref('vendor_orders/$userId').onValue.listen(
    (event) {
      final val = event.snapshot.value;
      final activeKeys = <String>{};
      if (val is Map) {
        for (final orderKey in val.keys) {
          activeKeys.add(orderKey.toString());
        }
      }

      // Cancel subscriptions for orders no longer present in vendor_orders/$userId
      final removedKeys =
          secondarySubs.keys.where((k) => !activeKeys.contains(k)).toList();
      for (final k in removedKeys) {
        secondarySubs.remove(k)?.cancel();
        secondaryMap.remove(k);
      }

      // Subscribe live to each secondary (multi-vendor) order so status changes stream in real time
      for (final idStr in activeKeys) {
        if (secondarySubs.containsKey(idStr)) continue;
        secondarySubs[idStr] = db.ref('orders/$idStr').onValue.listen(
          (orderEvent) {
            final orderVal = orderEvent.snapshot.value;
            if (orderVal is Map) {
              final map = Map<String, dynamic>.from(orderVal);
              map['id'] ??= idStr;
              secondaryMap[idStr] = VendorOrder.fromJson(map);
            } else {
              secondaryMap.remove(idStr);
            }
            emitMerged();
          },
          onError: (Object e) {
            debugPrint('[VendorOrdersList] Secondary order stream error: $e');
          },
        );
      }
      emitMerged();
    },
    onError: (Object e) {
      debugPrint('[VendorOrdersList] Index stream error: $e');
      emitMerged();
    },
  );

  ref.onDispose(() {
    subPrimary.cancel();
    subIndex.cancel();
    for (final s in secondarySubs.values) {
      s.cancel();
    }
    secondarySubs.clear();
    controller.close();
  });

  return controller.stream;
});

// ── Vendor Product CRUD Service ─────────────────────────────────────────────

class VendorProductService {
  VendorProductService(this._ref);
  final Ref _ref;

  fb_auth.FirebaseAuth? get _auth {
    try {
      return _ref.read(firebaseAuthProvider);
    } catch (_) {
      return null;
    }
  }

  FirebaseDatabase? get _db {
    try {
      return _ref.read(firebaseDatabaseProvider);
    } catch (_) {
      return null;
    }
  }

  DemoDataService get _demoData => _ref.read(demoDataServiceProvider);

  /// 1. ADD MEAL
  Future<String> addMeal(Map<String, dynamic> data) async {
    final currentUser = _auth?.currentUser;
    final userId = currentUser?.uid;
    UserProfile? profile;
    try {
      profile = _ref.read(currentProfileProvider);
    } catch (_) {}
    final isAdmin = profile?.isAdmin == true;

    final name = (data['name'] as String?)?.trim() ?? '';
    final price = (data['price'] as num?)?.toDouble() ?? 0.0;
    if (name.isEmpty) {
      throw Exception('اسم الوجبة مطلوب ولا يمكن أن يكون فارغاً.');
    }
    if (price <= 0) {
      throw Exception('سعر الوجبة يجب أن يكون أكبر من صفر.');
    }

    final imageUrl = data['image_url']?.toString() ?? '';
    if (imageUrl.length > 500000) {
      throw Exception('حجم الصورة كبير جداً. يرجى اختيار صورة أصغر.');
    }

    final productId = data['id'] as String? ??
        'prod-${DateTime.now().millisecondsSinceEpoch}';
    final nowIso = DateTime.now().toIso8601String();

    final fullData = {
      ...data,
      'id': productId,
      'vendor_id': userId ?? data['vendor_id'] ?? 'demo-vendor-omahmed-002',
      'is_deleted': false,
      'is_available': data['is_available'] as bool? ?? true,
      // Vendors cannot self-promote products as Admin featured via RTDB rules
      'is_featured': isAdmin ? (data['is_featured'] == true) : false,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    if (Firebase.apps.isNotEmpty && currentUser != null && _db != null) {
      await _db!.ref('products/$productId').set(fullData);
    } else {
      try {
        await _db?.ref('products/$productId').set(fullData);
      } catch (e) {
        debugPrint('[VendorProductService] addMeal RTDB error: $e');
      }
    }

    _demoData.addOrUpdateProduct(fullData);
    _invalidateProductProviders();
    return productId;
  }

  /// 2. EDIT MEAL (Strict Authorization)
  Future<void> editMeal({
    required String productId,
    required Map<String, dynamic> updates,
  }) async {
    UserProfile? profile;
    try {
      profile = _ref.read(currentProfileProvider);
    } catch (_) {}
    final currentUser = _auth?.currentUser;
    final userId = profile?.id ?? currentUser?.uid;
    final isAdmin = profile?.isAdmin == true;

    String? ownerVendorId;
    try {
      final snap = await _db?.ref('products/$productId').get();
      if (snap != null && snap.exists && snap.value is Map) {
        ownerVendorId = (snap.value as Map)['vendor_id']?.toString();
      }
    } catch (_) {}

    if (ownerVendorId == null) {
      final demoMatch =
          _demoData.rawProducts.where((p) => p['id'] == productId).toList();
      if (demoMatch.isNotEmpty) {
        ownerVendorId = demoMatch.first['vendor_id']?.toString();
      }
    }

    if (userId != null &&
        ownerVendorId != null &&
        ownerVendorId != userId &&
        !isAdmin) {
      throw Exception('غير مصرح لك بتعديل هذه الأكلة لأنها تابعة لمطبخ آخر.');
    }

    final name = updates['name'] as String?;
    final price = updates['price'] as num?;
    if (name != null && name.trim().isEmpty) {
      throw Exception('اسم الوجبة لا يمكن أن يكون فارغاً.');
    }
    if (price != null && price.toDouble() <= 0) {
      throw Exception('سعر الوجبة يجب أن يكون أكبر من صفر.');
    }

    final imageUrl = updates['image_url']?.toString() ?? '';
    if (imageUrl.length > 500000) {
      throw Exception('حجم الصورة كبير جداً. يرجى اختيار صورة أصغر.');
    }

    final sanitizedUpdates = Map<String, dynamic>.from(updates);
    if (!isAdmin) {
      sanitizedUpdates.remove('is_featured');
      sanitizedUpdates.remove('vendor_id');
    }

    final updatePayload = {
      ...sanitizedUpdates,
      'id': productId,
      'updated_at': DateTime.now().toIso8601String(),
    };

    try {
      await _db?.ref('products/$productId').update(updatePayload);
    } catch (_) {}

    _demoData.addOrUpdateProduct(updatePayload);
    _invalidateProductProviders();
  }

  /// Checks if the meal is referenced in any historical order
  Future<bool> hasHistoricalOrders(String productId) async {
    final demoOrders = _demoData.customerOrders;
    for (final order in demoOrders) {
      if (order.items.any((item) => item['product_id'] == productId)) {
        return true;
      }
    }
    final vendorOrders = _demoData.vendorOrders;
    for (final order in vendorOrders) {
      if (order.items.any((item) => item['product_id'] == productId)) {
        return true;
      }
    }

    try {
      final snap = await _db?.ref('orders').get();
      if (snap != null && snap.exists && snap.value is Map) {
        final ordersMap = snap.value as Map;
        for (final o in ordersMap.values) {
          if (o is Map) {
            final rawItems = o['items'] ?? o['order_items'];
            if (rawItems is List) {
              for (final item in rawItems) {
                if (item is Map && item['product_id'] == productId) {
                  return true;
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    return false;
  }

  /// 3. DELETE MEAL (Soft-Delete & Order History Preservation)
  Future<bool> deleteMeal(String productId) async {
    UserProfile? profile;
    try {
      profile = _ref.read(currentProfileProvider);
    } catch (_) {}
    final currentUser = _auth?.currentUser;
    final userId = profile?.id ?? currentUser?.uid;
    final isAdmin = profile?.isAdmin == true;

    String? ownerVendorId;
    try {
      final snap = await _db?.ref('products/$productId').get();
      if (snap != null && snap.exists && snap.value is Map) {
        ownerVendorId = (snap.value as Map)['vendor_id']?.toString();
      }
    } catch (_) {}

    if (ownerVendorId == null) {
      final demoMatch =
          _demoData.rawProducts.where((p) => p['id'] == productId).toList();
      if (demoMatch.isNotEmpty) {
        ownerVendorId = demoMatch.first['vendor_id']?.toString();
      }
    }

    if (userId != null &&
        ownerVendorId != null &&
        ownerVendorId != userId &&
        !isAdmin) {
      throw Exception(
          'أمان وحماية: غير مصرح لك بحذف هذه الأكلة لأنها تابعة لمطبخ آخر.');
    }

    final nowIso = DateTime.now().toIso8601String();
    final deletionUpdate = {
      'is_deleted': true,
      'is_available': false,
      'deleted_at': nowIso,
      'updated_at': nowIso,
    };

    try {
      await _db?.ref('products/$productId').update(deletionUpdate);
    } catch (_) {}

    _demoData.deleteProduct(productId);
    _invalidateProductProviders();
    return true;
  }

  void _invalidateProductProviders() {
    _ref.invalidate(myProductsProvider);
    _ref.invalidate(allProductsProvider);
    _ref.invalidate(featuredProductsProvider);
    _ref.invalidate(popularProductsProvider);
    _ref.invalidate(productsByCategoryProvider);
    _ref.invalidate(vendorProductsProvider);
    _ref.invalidate(searchResultsProvider);
  }
}

final vendorProductServiceProvider = Provider<VendorProductService>((ref) {
  return VendorProductService(ref);
});

// ── Vendor Products ────────────────────────────────────────────────────────────

final myProductsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid ??
      (Firebase.apps.isNotEmpty
          ? ref.read(firebaseAuthProvider).currentUser?.uid
          : null);
  if (userId == null || Firebase.apps.isEmpty) {
    if (kDebugMode && AppConfig.enableDemoAuth) {
      return Stream.value(
        ref
            .watch(demoDataServiceProvider)
            .rawProducts
            .where((p) => p['is_deleted'] != true)
            .toList(),
      );
    }
    return Stream.value(const []);
  }

  final db = ref.watch(firebaseDatabaseProvider);
  final controller = StreamController<List<Map<String, dynamic>>>();
  final sub = db
      .ref('products')
      .orderByChild('vendor_id')
      .equalTo(userId)
      .onValue
      .listen(
    (event) {
      if (controller.isClosed) return;
      final val = event.snapshot.value;
      if (val is Map) {
        final items = val.entries
            .where((e) => e.value is Map)
            .map((e) {
              final map = Map<String, dynamic>.from(e.value as Map);
              map['id'] ??= e.key.toString();
              return map;
            })
            .where((p) => p['is_deleted'] != true)
            .toList();
        controller.add(items);
      } else {
        controller.add(const []);
      }
    },
    onError: (Object e) {
      debugPrint('[MyProducts] Firebase stream error: $e');
      if (!controller.isClosed) controller.add(const []);
    },
  );

  ref.onDispose(() {
    sub.cancel();
    controller.close();
  });

  return controller.stream;
});

// ── Vendor Earnings (Real Revenue Minus Platform Commission, Never Fake) ──────

class VendorEarnings {
  VendorEarnings({
    this.todayTotal = 0,
    this.weekTotal = 0,
    this.monthTotal = 0,
    this.grossTotal = 0,
    this.commissionRatePercent = 10.0,
    this.commissionAmount = 0,
    this.netTotal = 0,
    this.totalOrders = 0,
  });

  final double todayTotal;
  final double weekTotal;
  final double monthTotal;
  final double grossTotal;
  final double commissionRatePercent;
  final double commissionAmount;
  final double netTotal;
  final int totalOrders;
}

final vendorEarningsProvider = FutureProvider<VendorEarnings>((ref) async {
  final orders = await ref.watch(vendorOrdersListProvider.future);
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid ??
      (Firebase.apps.isNotEmpty
          ? (ref.read(firebaseAuthProvider).currentUser?.uid ?? '')
          : '');
  final settings = ref.watch(appSettingsProvider).asData?.value ?? const {};
  final commissionRate =
      (settings['commission_rate_percent'] as num?)?.toDouble() ?? 10.0;

  if (orders.isEmpty) {
    return VendorEarnings(commissionRatePercent: commissionRate);
  }

  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final weekStart = now.subtract(const Duration(days: 7));
  final monthStart = DateTime(now.year, now.month, 1);

  double todayTotal = 0, weekTotal = 0, monthTotal = 0, grossTotal = 0;
  int count = 0;

  for (final order in orders) {
    if (order.status == 'cancelled' || order.status == 'rejected') continue;
    count++;
    final share = userId.isNotEmpty
        ? order.subtotalForVendor(userId)
        : order.totalAmount;
    grossTotal += share;
    if (order.createdAt.isAfter(todayStart)) todayTotal += share;
    if (order.createdAt.isAfter(weekStart)) weekTotal += share;
    if (order.createdAt.isAfter(monthStart)) monthTotal += share;
  }

  final commissionAmount = grossTotal * (commissionRate / 100.0);
  final netTotal = (grossTotal - commissionAmount).clamp(0.0, double.infinity);

  return VendorEarnings(
    todayTotal: todayTotal,
    weekTotal: weekTotal,
    monthTotal: monthTotal,
    grossTotal: grossTotal,
    commissionRatePercent: commissionRate,
    commissionAmount: commissionAmount,
    netTotal: netTotal,
    totalOrders: count,
  );
});
