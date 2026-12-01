import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/entities/category.dart';
import '../../../../core/domain/entities/order_model.dart';
import '../../../../core/domain/entities/promo_code.dart';
import '../../../../core/domain/entities/support_ticket.dart';
import '../../../../core/domain/entities/vendor.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/app_settings_service.dart';
import '../../../../core/services/promo_service.dart';
import '../../../../core/services/support_service.dart';
import '../../../customer/data/models/category_model.dart';
import '../../../customer/data/models/vendor_model.dart';

// ── Live Users / Customers Stream ─────────────────────────────────────────────

final adminUsersProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('profiles').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Map<String, dynamic>>[];
    final list = val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return m;
        })
        .toList();
    list.sort((a, b) =>
        (b['created_at']?.toString() ?? '').compareTo(a['created_at']?.toString() ?? ''));
    return list;
  });
});

// ── Live Vendors Stream (Includes Pending, Active, Suspended) ─────────────────

final adminVendorsProvider = StreamProvider<List<Vendor>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('vendors').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Vendor>[];
    final list = val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return VendorModel.fromJson(m);
        })
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });
});

// ── Live All Products Stream (For Admin Moderation) ───────────────────────────

final adminProductsProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('products').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Map<String, dynamic>>[];
    final list = val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return m;
        })
        .toList();
    list.sort((a, b) =>
        (b['created_at']?.toString() ?? '').compareTo(a['created_at']?.toString() ?? ''));
    return list;
  });
});

// ── Live Categories Stream ────────────────────────────────────────────────────

final adminCategoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('categories').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Category>[];
    final list = val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return CategoryModel.fromJson(m);
        })
        .toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  });
});

// ── Live Orders Stream ────────────────────────────────────────────────────────

final adminOrdersProvider = StreamProvider<List<OrderModel>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('orders').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <OrderModel>[];
    final list = val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return OrderModel.fromJson(m);
        })
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });
});

// ── Promos, Support Tickets & Banners ─────────────────────────────────────────

final adminPromosProvider = FutureProvider<List<PromoCode>>((ref) {
  return ref.watch(promoServiceProvider).getAllPromoCodes();
});

final adminTicketsProvider = StreamProvider<List<SupportTicket>>((ref) {
  final limit = ref.watch(adminTicketsLimitProvider);
  return ref.watch(supportServiceProvider).watchAllTickets(limit: limit);
});

final adminNotificationsProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  if (Firebase.apps.isEmpty) return Stream.value(const []);
  return ref.watch(supportServiceProvider).watchAdminNotifications();
});

final adminAuditLogsProvider = StreamProvider<List<AdminAuditLog>>((ref) {
  if (Firebase.apps.isEmpty) return Stream.value(const []);
  return ref.watch(supportServiceProvider).watchAdminAuditLogs(limit: 80);
});

final authorizedAdminsProvider =
    FutureProvider<List<AuthorizedAdminSummary>>((ref) {
  if (Firebase.apps.isEmpty) return Future.value(const []);
  return ref.watch(supportServiceProvider).fetchAuthorizedAdmins();
});

final adminBannersProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('banners').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Map<String, dynamic>>[];
    return val.entries
        .where((e) => e.value is Map)
        .map((e) {
          final m = Map<String, dynamic>.from(e.value as Map);
          m['id'] ??= e.key.toString();
          return m;
        })
        .toList();
  });
});

// ── Admin Control Service ─────────────────────────────────────────────────────

class AdminControlService {
  AdminControlService(this._ref);
  final Ref _ref;

  Future<void> manageVendor(String vendorId, String action) async {
    try {
      await _ref
          .read(firebaseFunctionsProvider)
          .httpsCallable('adminManageVendor')
          .call({'vendor_id': vendorId, 'action': action});
      return;
    } catch (_) {}

    final db = _ref.read(firebaseDatabaseProvider);
    final patch = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (action == 'approve') {
      patch['is_verified'] = true;
      patch['is_active'] = true;
    } else if (action == 'unverify') {
      patch['is_verified'] = false;
    } else if (action == 'suspend') {
      patch['is_active'] = false;
    } else if (action == 'activate') {
      patch['is_active'] = true;
    }
    await db.ref('vendors/$vendorId').update(patch);
  }

  Future<void> manageUserSuspended(String uid, bool suspend) async {
    try {
      await _ref
          .read(firebaseFunctionsProvider)
          .httpsCallable('adminManageUser')
          .call({'user_id': uid, 'action': suspend ? 'suspend' : 'unsuspend'});
      return;
    } catch (_) {}

    await _ref.read(firebaseDatabaseProvider).ref('profiles/$uid').update({
      'is_suspended': suspend,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> verifyOrderPayment(String orderId, bool approved) async {
    try {
      await _ref
          .read(firebaseFunctionsProvider)
          .httpsCallable('adminVerifyPayment')
          .call({'order_id': orderId, 'approved': approved});
      return;
    } catch (_) {}

    await _ref.read(firebaseDatabaseProvider).ref('orders/$orderId').update({
      'payment_status': approved ? 'verified' : 'failed',
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> updateOrderStatus(String orderId, String status,
      {String? note}) async {
    try {
      await _ref
          .read(firebaseFunctionsProvider)
          .httpsCallable('updateOrderStatus')
          .call({
        'order_id': orderId,
        'status': status,
        if (note != null) 'note': note,
      });
      return;
    } catch (_) {}

    await _ref.read(firebaseDatabaseProvider).ref('orders/$orderId').update({
      'status': status,
      'order_status': status,
      if (note != null) 'cancel_reason': note,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> saveCategory({
    String? id,
    required String name,
    required String nameEn,
    required int sortOrder,
  }) async {
    final db = _ref.read(firebaseDatabaseProvider);
    final ref = id != null ? db.ref('categories/$id') : db.ref('categories').push();
    await ref.set({
      'id': id ?? ref.key,
      'name': name.trim(),
      'name_en': nameEn.trim(),
      'sort_order': sortOrder,
      'is_active': true,
    });
  }

  Future<void> deleteCategory(String id) async {
    await _ref.read(firebaseDatabaseProvider).ref('categories/$id').remove();
  }

  Future<void> toggleProductFeatured(String productId, bool featured) async {
    await _ref
        .read(firebaseDatabaseProvider)
        .ref('products/$productId')
        .update({'is_featured': featured});
  }

  Future<void> toggleProductDeleted(String productId, bool deleted) async {
    await _ref.read(firebaseDatabaseProvider).ref('products/$productId').update({
      'is_deleted': deleted,
      if (deleted) 'is_available': false,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> saveBanner({
    required String title,
    required String subtitle,
  }) async {
    final ref = _ref.read(firebaseDatabaseProvider).ref('banners').push();
    await ref.set({
      'id': ref.key,
      'title': title.trim(),
      'subtitle': subtitle.trim(),
      'is_active': true,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deleteBanner(String id) async {
    await _ref.read(firebaseDatabaseProvider).ref('banners/$id').remove();
  }

  Future<void> updatePlatformSetting(String key, dynamic value) async {
    final adminId = _ref.read(firebaseAuthProvider).currentUser?.uid ?? 'admin';
    await _ref
        .read(appSettingsServiceProvider)
        .updateSetting(key, value, adminId: adminId);
  }
}

final adminControlServiceProvider = Provider<AdminControlService>((ref) {
  return AdminControlService(ref);
});
