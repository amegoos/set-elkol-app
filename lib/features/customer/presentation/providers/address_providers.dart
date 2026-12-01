import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/entities/address.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

/// Streams the authenticated user's saved delivery addresses from `/addresses/$uid`.
final userAddressesProvider = StreamProvider<List<Address>>((ref) {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid ?? authState.profile?.id;
  if (userId == null || userId.isEmpty) {
    return Stream.value(const []);
  }

  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('addresses/$userId').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Address>[];

    final list = <Address>[];
    for (final entry in val.entries) {
      if (entry.value is! Map) continue;
      final map = Map<String, dynamic>.from(entry.value as Map);
      list.add(
        Address(
          id: map['id']?.toString() ?? entry.key.toString(),
          userId: map['user_id']?.toString() ?? userId,
          label: map['label']?.toString() ?? 'المنزل',
          governorate: map['governorate']?.toString() ?? 'القاهرة',
          area: map['area']?.toString() ?? '',
          streetAddress: (map['street_address'] ?? map['street'] ?? '').toString(),
          buildingDetails: map['building_details']?.toString(),
          latitude: (map['latitude'] as num?)?.toDouble(),
          longitude: (map['longitude'] as num?)?.toDouble(),
          isDefault: map['is_default'] == true,
          createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '') ??
              DateTime.now(),
        ),
      );
    }

    list.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return list;
  });
});

/// Currently selected delivery address ID across Home and Checkout.
final selectedAddressIdProvider = StateProvider<String?>((ref) => null);

/// Resolves the active delivery address (user selection -> default saved -> null).
final activeDeliveryAddressProvider = Provider<Address?>((ref) {
  final addresses = ref.watch(userAddressesProvider).asData?.value ?? const [];
  if (addresses.isEmpty) return null;
  final selectedId = ref.watch(selectedAddressIdProvider);
  if (selectedId != null) {
    for (final a in addresses) {
      if (a.id == selectedId) return a;
    }
  }
  for (final a in addresses) {
    if (a.isDefault) return a;
  }
  return addresses.first;
});

class AddressService {
  AddressService(this._ref);
  final Ref _ref;

  Future<String?> saveAddress({
    String? existingId,
    required String label,
    required String governorate,
    required String area,
    required String streetAddress,
    String? buildingDetails,
    double? latitude,
    double? longitude,
    bool isDefault = false,
  }) async {
    final user = _ref.read(firebaseAuthProvider).currentUser;
    if (user == null) {
      return 'يجب تسجيل الدخول أولاً لحفظ العنوان';
    }

    final db = _ref.read(firebaseDatabaseProvider);
    final baseRef = db.ref('addresses/${user.uid}');
    final id = existingId ?? baseRef.push().key!;
    final nowIso = DateTime.now().toIso8601String();

    try {
      if (isDefault) {
        final existingSnap = await baseRef.get();
        if (existingSnap.exists && existingSnap.value is Map) {
          final existing = existingSnap.value as Map;
          for (final k in existing.keys) {
            if (k.toString() != id) {
              await baseRef.child('$k').update({'is_default': false});
            }
          }
        }
      }

      await baseRef.child(id).set({
        'id': id,
        'user_id': user.uid,
        'label': label.trim(),
        'governorate': governorate.trim(),
        'area': area.trim(),
        'street_address': streetAddress.trim(),
        if (buildingDetails != null && buildingDetails.trim().isNotEmpty)
          'building_details': buildingDetails.trim(),
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'is_default': isDefault,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      _ref.read(selectedAddressIdProvider.notifier).state = id;
      return null;
    } catch (e) {
      debugPrint('[AddressService] Error saving address: $e');
      return 'تعذر حفظ العنوان: $e';
    }
  }

  Future<void> setDefault(String addressId) async {
    final user = _ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;
    final db = _ref.read(firebaseDatabaseProvider);
    final baseRef = db.ref('addresses/${user.uid}');
    final snap = await baseRef.get();
    if (snap.exists && snap.value is Map) {
      final data = snap.value as Map;
      for (final key in data.keys) {
        await baseRef.child('$key').update({
          'is_default': key.toString() == addressId,
        });
      }
      _ref.read(selectedAddressIdProvider.notifier).state = addressId;
    }
  }

  Future<void> deleteAddress(String addressId) async {
    final user = _ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;
    await _ref
        .read(firebaseDatabaseProvider)
        .ref('addresses/${user.uid}/$addressId')
        .remove();
  }
}

final addressServiceProvider = Provider<AddressService>((ref) {
  return AddressService(ref);
});
