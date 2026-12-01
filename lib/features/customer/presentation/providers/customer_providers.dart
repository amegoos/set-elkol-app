import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/data/demo_data_service.dart';
import '../../../../core/domain/entities/category.dart';
import '../../../../core/domain/entities/order_model.dart';
import '../../../../core/domain/entities/product.dart';
import '../../../../core/domain/entities/promo_code.dart';
import '../../../../core/domain/entities/vendor.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/models/category_model.dart';
import '../../data/models/product_model.dart';
import '../../data/models/vendor_model.dart';

export '../../../../core/domain/entities/order_model.dart';

// ── Cart State ────────────────────────────────────────────────────────────────

class CartItem {
  CartItem({required this.product, required this.quantity});
  final Product product;
  int quantity;
}

class CartState {
  CartState({
    this.items = const {},
    this.appliedPromo,
    this.promoDiscount = 0.0,
    this.isFreeDelivery = false,
  });

  final Map<String, CartItem> items; // productId -> CartItem
  final PromoCode? appliedPromo;
  final double promoDiscount;
  final bool isFreeDelivery;

  double get subtotal => items.values.fold(
      0, (sum, item) => sum + item.product.effectivePrice * item.quantity);

  double get totalAfterDiscount =>
      (subtotal - promoDiscount).clamp(0, double.infinity);

  int get totalItems =>
      items.values.fold(0, (sum, item) => sum + item.quantity);

  bool get isEmpty => items.isEmpty;

  Set<String> get vendorIds => items.values
      .map((i) => i.product.vendorId)
      .where((id) => id.isNotEmpty)
      .toSet();

  String? get vendorId => items.values.firstOrNull?.product.vendorId;

  Vendor? get vendor => items.values.firstOrNull?.product.vendor;

  Map<String, List<CartItem>> get itemsByVendor {
    final map = <String, List<CartItem>>{};
    for (final item in items.values) {
      final vId = item.product.vendorId;
      map.putIfAbsent(vId, () => []).add(item);
    }
    return map;
  }

  bool get isMultiVendor => vendorIds.length > 1;

  double get estimatedDeliveryFee {
    if (isFreeDelivery) return 0.0;
    if (isEmpty) return 0.0;
    if (isMultiVendor) {
      return 20.0 + (vendorIds.length - 1) * 10.0;
    }
    return vendor?.deliveryFee ?? 20.0;
  }
}

class CartNotifier extends StateNotifier<CartState> {
  CartNotifier([this._prefs]) : super(CartState()) {
    _hydrateFromPrefs();
  }

  final SharedPreferences? _prefs;
  static const _storageKey = 'persisted_cart_v2';

  void _hydrateFromPrefs() {
    if (_prefs == null) return;
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final restored = <String, CartItem>{};
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final prodMap = map['product'];
        if (prodMap is! Map) continue;
        final product =
            ProductModel.fromJson(Map<String, dynamic>.from(prodMap));
        final qty = (map['quantity'] as num?)?.toInt() ?? 1;
        if (product.inStock && qty > 0) {
          restored[product.id] = CartItem(product: product, quantity: qty);
        }
      }
      if (restored.isNotEmpty) {
        state = CartState(items: restored);
      }
    } catch (e) {
      debugPrint('[CartNotifier] Restore error: $e');
    }
  }

  void _persist() {
    if (_prefs == null) return;
    try {
      final payload = state.items.values.map((item) {
        final pm = item.product is ProductModel
            ? (item.product as ProductModel).toJson()
            : ProductModel(
                id: item.product.id,
                vendorId: item.product.vendorId,
                categoryId: item.product.categoryId,
                name: item.product.name,
                price: item.product.price,
                isAvailable: item.product.isAvailable,
                isFeatured: item.product.isFeatured,
                isVegetarian: item.product.isVegetarian,
                isSpicy: item.product.isSpicy,
                additionalImages: item.product.additionalImages,
                createdAt: item.product.createdAt,
                updatedAt: item.product.updatedAt,
                description: item.product.description,
                imageUrl: item.product.imageUrl,
                availableQuantity: item.product.availableQuantity,
                preparationTimeMinutes: item.product.preparationTimeMinutes,
                discountPrice: item.product.discountPrice,
                isDeleted: item.product.isDeleted,
              ).toJson();
        return {'quantity': item.quantity, 'product': pm};
      }).toList();
      _prefs.setString(_storageKey, jsonEncode(payload));
    } catch (e) {
      debugPrint('[CartNotifier] Persist error: $e');
    }
  }

  /// Multi-vendor cart supported. Enforces availability & stock caps.
  /// Always returns false (no vendor conflict).
  bool addItem(Product product, {int quantity = 1}) {
    if (!product.inStock || quantity <= 0) {
      return false;
    }
    final maxCap = product.availableQuantity ?? 50;
    final newItems = Map<String, CartItem>.from(state.items);
    if (newItems.containsKey(product.id)) {
      final nextQty = (newItems[product.id]!.quantity + quantity).clamp(1, maxCap);
      newItems[product.id] = CartItem(product: product, quantity: nextQty);
    } else {
      newItems[product.id] = CartItem(
        product: product,
        quantity: quantity.clamp(1, maxCap),
      );
    }
    state = CartState(
      items: newItems,
      appliedPromo: state.appliedPromo,
      promoDiscount: state.promoDiscount,
      isFreeDelivery: state.isFreeDelivery,
    );
    _persist();
    return false;
  }

  void removeItem(String productId) {
    final newItems = Map<String, CartItem>.from(state.items);
    newItems.remove(productId);
    state = CartState(
      items: newItems,
      appliedPromo: newItems.isEmpty ? null : state.appliedPromo,
      promoDiscount: newItems.isEmpty ? 0.0 : state.promoDiscount,
      isFreeDelivery: newItems.isEmpty ? false : state.isFreeDelivery,
    );
    _persist();
  }

  void updateQuantity(String productId, int qty) {
    if (qty <= 0) {
      removeItem(productId);
      return;
    }
    final newItems = Map<String, CartItem>.from(state.items);
    if (newItems.containsKey(productId)) {
      final item = newItems[productId]!;
      final maxCap = item.product.availableQuantity ?? 50;
      newItems[productId] = CartItem(
        product: item.product,
        quantity: qty.clamp(1, maxCap),
      );
      state = CartState(
        items: newItems,
        appliedPromo: state.appliedPromo,
        promoDiscount: state.promoDiscount,
        isFreeDelivery: state.isFreeDelivery,
      );
      _persist();
    }
  }

  /// Syncs cart items with latest catalog; drops items that were soft-deleted or made unavailable.
  void syncWithCatalog(List<Product> catalog) {
    if (state.items.isEmpty) return;
    final byId = {for (final p in catalog) p.id: p};
    var changed = false;
    final nextItems = <String, CartItem>{};
    for (final entry in state.items.entries) {
      final latest = byId[entry.key];
      if (latest == null) {
        nextItems[entry.key] = entry.value;
      } else if (!latest.inStock) {
        changed = true;
      } else {
        final maxCap = latest.availableQuantity ?? 50;
        nextItems[entry.key] = CartItem(
          product: latest,
          quantity: entry.value.quantity.clamp(1, maxCap),
        );
        if (latest != entry.value.product) changed = true;
      }
    }
    if (changed) {
      state = CartState(
        items: nextItems,
        appliedPromo: state.appliedPromo,
        promoDiscount: state.promoDiscount,
        isFreeDelivery: state.isFreeDelivery,
      );
      _persist();
    }
  }

  void clear() {
    state = CartState();
    _prefs?.remove(_storageKey);
  }

  void applyPromo({
    required PromoCode promo,
    required double discount,
    bool isFreeDelivery = false,
  }) {
    state = CartState(
      items: state.items,
      appliedPromo: promo,
      promoDiscount: discount,
      isFreeDelivery: isFreeDelivery,
    );
  }

  void removePromo() {
    state = CartState(
      items: state.items,
      appliedPromo: null,
      promoDiscount: 0.0,
      isFreeDelivery: false,
    );
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {}
  return CartNotifier(prefs);
});

// ── Banners ───────────────────────────────────────────────────────────────────

final bannersProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('banners').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Map<String, dynamic>>[];
    final list = <Map<String, dynamic>>[];
    for (final entry in val.entries) {
      if (entry.value is! Map) continue;
      final map = Map<String, dynamic>.from(entry.value as Map);
      map['id'] ??= entry.key.toString();
      if (map['is_active'] != false) {
        list.add(map);
      }
    }
    return list;
  });
});

// ── Categories ─────────────────────────────────────────────────────────────────

final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  final demoData = ref.watch(demoDataServiceProvider);
  try {
    final db = ref.watch(firebaseDatabaseProvider);
    final snapshot = await db
        .ref('categories')
        .get()
        .timeout(const Duration(milliseconds: 3000));
    if (snapshot.exists && snapshot.value != null && snapshot.value is Map) {
      final data = snapshot.value as Map;
      final list = data.entries
          .where((e) => e.value is Map)
          .map((e) {
            final map = Map<String, dynamic>.from(e.value as Map);
            map['id'] ??= e.key.toString();
            if (map['is_active'] == false) return null;
            return CategoryModel.fromJson(map);
          })
          .whereType<Category>()
          .toList();
      list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      if (list.isNotEmpty) return list;
    }
  } catch (e) {
    debugPrint('[CategoriesProvider] Firebase fetch error: $e');
  }
  return demoData.categories;
});

final selectedCategoryProvider = StateProvider<String?>((ref) => null);

// ── All Active Vendors (Live RTDB stream-backed, no stale Future cache) ──────

bool _isPlaceholderDemoId(String id) =>
    id == '00000000-0000-0000-0000-000000000001' || id.startsWith('demo-');

final _liveVendorsSnapshotProvider =
    StreamProvider<Map<String, dynamic>?>((ref) {
  if (Firebase.apps.isEmpty) return Stream.value(null);
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('vendors').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is Map) {
      return Map<String, dynamic>.from(val);
    }
    return <String, dynamic>{};
  });
});

final vendorsProvider = FutureProvider<List<Vendor>>((ref) async {
  final demoData = ref.watch(demoDataServiceProvider);
  final liveMapAsync = ref.watch(_liveVendorsSnapshotProvider);
  final liveRaw = liveMapAsync.asData?.value;

  final realVendors = <String, Vendor>{};

  void ingestRaw(Map data) {
    for (final e in data.entries) {
      if (e.value is! Map) continue;
      final map = Map<String, dynamic>.from(e.value as Map);
      map['id'] ??= e.key.toString();
      final vendor = VendorModel.fromJson(map);
      if (vendor.isActive && !_isPlaceholderDemoId(vendor.id)) {
        realVendors[vendor.id] = vendor;
      }
    }
  }

  if (liveRaw != null) {
    ingestRaw(liveRaw);
  } else if (Firebase.apps.isNotEmpty) {
    try {
      final db = ref.watch(firebaseDatabaseProvider);
      final snapshot = await db
          .ref('vendors')
          .get()
          .timeout(const Duration(milliseconds: 3500));
      if (snapshot.exists && snapshot.value is Map) {
        ingestRaw(snapshot.value as Map);
      }
    } catch (e) {
      debugPrint('[VendorsProvider] Firebase fetch note: $e');
    }
  }

  // Only show real active vendors when live Firebase vendors exist.
  // Keep sample catalog fallback strictly when no live vendors exist yet or demo auth is enabled.
  if (realVendors.isNotEmpty) {
    return realVendors.values.toList();
  }
  return demoData.vendors;
});

final vendorDetailProvider =
    FutureProvider.family<Vendor?, String>((ref, vendorId) async {
  final demoData = ref.watch(demoDataServiceProvider);
  if (Firebase.apps.isNotEmpty) {
    try {
      final db = ref.watch(firebaseDatabaseProvider);
      final snapshot = await db
          .ref('vendors/$vendorId')
          .get()
          .timeout(const Duration(milliseconds: 2500));
      if (snapshot.exists && snapshot.value is Map) {
        final map = Map<String, dynamic>.from(snapshot.value as Map);
        map['id'] ??= vendorId;
        return VendorModel.fromJson(map);
      }
    } catch (e) {
      debugPrint('[VendorDetail] Firebase fetch fallback: $e');
    }
  }

  return demoData.vendors.where((v) => v.id == vendorId).firstOrNull;
});

// ── Shared Root Products Provider (Single Network Call + Real-time Stream) ────

class AllProductsNotifier extends StateNotifier<AsyncValue<List<Product>>> {
  AllProductsNotifier(this._demoData, this._db)
      : super(AsyncValue.data(
            _demoData.products.where((p) => !p.isDeleted).toList())) {
    _init();
  }

  final DemoDataService _demoData;
  final FirebaseDatabase _db;
  StreamSubscription? _subChanged;
  StreamSubscription? _subAdded;
  StreamSubscription? _subRemoved;

  List<Product> _effectiveCatalog(Map<String, Product> liveMap) {
    if (liveMap.isNotEmpty) {
      return liveMap.values.toList();
    }
    return _demoData.products.where((p) => !p.isDeleted).toList();
  }

  Future<void> _init() async {
    if (Firebase.apps.isEmpty) return;

    final Map<String, Product> liveProductMap = {};

    try {
      final snapshot = await _db
          .ref('products')
          .get()
          .timeout(const Duration(milliseconds: 3500));
      if (snapshot.exists && snapshot.value != null && snapshot.value is Map) {
        final data = snapshot.value as Map;
        for (final e in data.entries) {
          if (e.value is! Map) continue;
          final map = Map<String, dynamic>.from(e.value as Map);
          map['id'] ??= e.key.toString();
          if (map['is_deleted'] == true) {
            liveProductMap.remove(map['id']);
          } else {
            final prod = ProductModel.fromJson(map);
            liveProductMap[prod.id] = prod;
          }
        }
        if (mounted) {
          state = AsyncValue.data(_effectiveCatalog(liveProductMap));
        }
      }
    } catch (e) {
      debugPrint('[AllProductsNotifier] Firebase fetch note: $e');
    }

    _subChanged = _db.ref('products').onChildChanged.listen((event) {
      if (!mounted) return;
      if (event.snapshot.value != null && event.snapshot.value is Map) {
        final map = Map<String, dynamic>.from(event.snapshot.value as Map);
        final key = event.snapshot.key ?? map['id'];
        if (key != null) map['id'] ??= key.toString();
        if (map['is_deleted'] == true) {
          liveProductMap.remove(key?.toString());
        } else {
          final prod = ProductModel.fromJson(map);
          liveProductMap[prod.id] = prod;
        }
        state = AsyncValue.data(_effectiveCatalog(liveProductMap));
      }
    });

    _subAdded = _db.ref('products').onChildAdded.listen((event) {
      if (!mounted) return;
      if (event.snapshot.value != null && event.snapshot.value is Map) {
        final map = Map<String, dynamic>.from(event.snapshot.value as Map);
        final key = event.snapshot.key ?? map['id'];
        if (key != null) map['id'] ??= key.toString();
        if (map['is_deleted'] != true) {
          final prod = ProductModel.fromJson(map);
          liveProductMap[prod.id] = prod;
          state = AsyncValue.data(_effectiveCatalog(liveProductMap));
        }
      }
    });

    _subRemoved = _db.ref('products').onChildRemoved.listen((event) {
      if (!mounted) return;
      final key = event.snapshot.key;
      if (key != null) {
        liveProductMap.remove(key);
        state = AsyncValue.data(_effectiveCatalog(liveProductMap));
      }
    });
  }

  @override
  void dispose() {
    _subChanged?.cancel();
    _subAdded?.cancel();
    _subRemoved?.cancel();
    super.dispose();
  }
}

final allProductsProvider =
    StateNotifierProvider<AllProductsNotifier, AsyncValue<List<Product>>>((ref) {
  final demoData = ref.watch(demoDataServiceProvider);
  final db = ref.watch(firebaseDatabaseProvider);
  return AllProductsNotifier(demoData, db);
});

/// Hydrates every product with its matching live Vendor & Category metadata.
final enrichedProductsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final rawAsync = ref.watch(allProductsProvider);
  final vendors = ref.watch(vendorsProvider).asData?.value ?? const [];
  final categories = ref.watch(categoriesProvider).asData?.value ?? const [];

  final vendorById = {for (final v in vendors) v.id: v};
  final catById = {for (final c in categories) c.id: c};

  return rawAsync.whenData((all) {
    return all
        .where((p) {
          if (p.isDeleted) return false;
          final v = vendorById[p.vendorId];
          if (v != null && !v.isActive) return false;
          return true;
        })
        .map((p) {
          final v = p.vendor ?? vendorById[p.vendorId];
          final c = p.category ?? catById[p.categoryId];
          if (v == p.vendor && c == p.category) return p;
          return p.copyWith(vendor: v, category: c);
        })
        .toList();
  });
});

final featuredProductsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final allAsync = ref.watch(enrichedProductsProvider);
  return allAsync.whenData((all) => all
      .where((p) => p.isFeatured && p.isAvailable && !p.isDeleted)
      .toList());
});

final popularProductsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final allAsync = ref.watch(enrichedProductsProvider);
  return allAsync.whenData((all) {
    final active =
        all.where((p) => p.isAvailable && !p.isDeleted).toList();
    active.sort((a, b) => (b.rating ?? 4.8).compareTo(a.rating ?? 4.8));
    return active;
  });
});

final recentProductsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final allAsync = ref.watch(enrichedProductsProvider);
  return allAsync.whenData((all) {
    final active =
        all.where((p) => p.isAvailable && !p.isDeleted).toList();
    active.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return active;
  });
});

final productsByCategoryProvider =
    Provider.family<AsyncValue<List<Product>>, String?>((ref, categoryId) {
  final allAsync = ref.watch(enrichedProductsProvider);
  return allAsync.whenData((all) {
    if (categoryId == null) {
      return all.where((p) => p.isAvailable && !p.isDeleted).toList();
    }
    return all
        .where((p) =>
            p.isAvailable && !p.isDeleted && p.categoryId == categoryId)
        .toList();
  });
});

final vendorProductsProvider =
    Provider.family<AsyncValue<List<Product>>, String>((ref, vendorId) {
  final allAsync = ref.watch(enrichedProductsProvider);
  return allAsync.whenData((all) {
    return all
        .where((p) =>
            p.isAvailable &&
            !p.isDeleted &&
            (vendorId.isEmpty || p.vendorId == vendorId))
        .toList();
  });
});

// ── Search & Filters ──────────────────────────────────────────────────────────

enum SearchSortOption { relevance, priceLowToHigh, priceHighToLow, topRated }

class SearchFilterState {
  const SearchFilterState({
    this.categoryId,
    this.healthyOnly = false,
    this.spicyOnly = false,
    this.maxPrice,
    this.sort = SearchSortOption.relevance,
  });

  final String? categoryId;
  final bool healthyOnly;
  final bool spicyOnly;
  final double? maxPrice;
  final SearchSortOption sort;

  SearchFilterState copyWith({
    String? categoryId,
    bool clearCategory = false,
    bool? healthyOnly,
    bool? spicyOnly,
    double? maxPrice,
    bool clearMaxPrice = false,
    SearchSortOption? sort,
  }) {
    return SearchFilterState(
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      healthyOnly: healthyOnly ?? this.healthyOnly,
      spicyOnly: spicyOnly ?? this.spicyOnly,
      maxPrice: clearMaxPrice ? null : (maxPrice ?? this.maxPrice),
      sort: sort ?? this.sort,
    );
  }
}

final searchQueryProvider = StateProvider<String>((ref) => '');
final searchFilterProvider =
    StateProvider<SearchFilterState>((ref) => const SearchFilterState());

class RecentSearchesNotifier extends StateNotifier<List<String>> {
  RecentSearchesNotifier([this._prefs]) : super(const []) {
    if (_prefs != null) {
      state = _prefs.getStringList(_key) ?? const [];
    }
  }

  final SharedPreferences? _prefs;
  static const _key = 'recent_searches_v1';

  void addQuery(String query) {
    final clean = query.trim();
    if (clean.length < 2) return;
    final updated = [clean, ...state.where((q) => q != clean)].take(8).toList();
    state = updated;
    _prefs?.setStringList(_key, updated);
  }

  void clear() {
    state = const [];
    _prefs?.remove(_key);
  }
}

final recentSearchesProvider =
    StateNotifierProvider<RecentSearchesNotifier, List<String>>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {}
  return RecentSearchesNotifier(prefs);
});

final searchResultsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final query = ref.watch(searchQueryProvider).trim().toLowerCase();
  final filter = ref.watch(searchFilterProvider);
  final allAsync = ref.watch(enrichedProductsProvider);

  final hasFilter = filter.categoryId != null ||
      filter.healthyOnly ||
      filter.spicyOnly ||
      filter.maxPrice != null;
  if (query.isEmpty && !hasFilter) return const AsyncValue.data([]);

  return allAsync.whenData((all) {
    final filtered = all.where((p) {
      if (!p.isAvailable || p.isDeleted) return false;
      if (filter.categoryId != null && p.categoryId != filter.categoryId) {
        return false;
      }
      if (filter.healthyOnly && !p.isVegetarian) return false;
      if (filter.spicyOnly && !p.isSpicy) return false;
      if (filter.maxPrice != null && p.effectivePrice > filter.maxPrice!) {
        return false;
      }
      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          (p.nameEn?.toLowerCase().contains(query) ?? false) ||
          (p.description?.toLowerCase().contains(query) ?? false) ||
          (p.ingredients?.toLowerCase().contains(query) ?? false) ||
          (p.category?.name.toLowerCase().contains(query) ?? false) ||
          (p.category?.nameEn?.toLowerCase().contains(query) ?? false) ||
          (p.vendor?.name.toLowerCase().contains(query) ?? false);
    }).toList();

    switch (filter.sort) {
      case SearchSortOption.priceLowToHigh:
        filtered.sort((a, b) => a.effectivePrice.compareTo(b.effectivePrice));
      case SearchSortOption.priceHighToLow:
        filtered.sort((a, b) => b.effectivePrice.compareTo(a.effectivePrice));
      case SearchSortOption.topRated:
        filtered.sort((a, b) => (b.rating ?? 4.8).compareTo(a.rating ?? 4.8));
      case SearchSortOption.relevance:
        break;
    }
    return filtered;
  });
});

// ── Favorites (Live stream matched against real Firebase + Catalog products) ─

final favoriteIdsProvider = StreamProvider<Set<String>>((ref) {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid;
  if (userId == null) return Stream.value(const <String>{});

  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('favorites/$userId').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <String>{};
    return val.entries
        .where((e) => e.value == true)
        .map((e) => e.key.toString())
        .toSet();
  });
});

final favoritesProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final idsAsync = ref.watch(favoriteIdsProvider);
  final allAsync = ref.watch(enrichedProductsProvider);

  return idsAsync.when(
    data: (ids) => allAsync.whenData(
      (all) => all
          .where((p) => !p.isDeleted && ids.contains(p.id))
          .toList(),
    ),
    loading: () => const AsyncValue.loading(),
    error: (e, st) => AsyncValue.error(e, st),
  );
});

final isFavoriteProvider = Provider.family<bool, String>((ref, productId) {
  final ids = ref.watch(favoriteIdsProvider).asData?.value ?? const <String>{};
  return ids.contains(productId);
});

// ── Product Reviews Stream ────────────────────────────────────────────────────

final productReviewsProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, productId) {
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('reviews/$productId').onValue.map((event) {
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

// ── Customer Orders (Live stream, no fake demo orders for signed-in accounts) ─

final customerOrdersProvider = StreamProvider<List<OrderModel>>((ref) {
  final authState = ref.watch(authProvider);
  final userId = authState.user?.uid;

  if (userId == null || Firebase.apps.isEmpty) {
    if (kDebugMode && AppConfig.enableDemoAuth) {
      return Stream.value(ref.watch(demoDataServiceProvider).customerOrders);
    }
    return Stream.value(const <OrderModel>[]);
  }

  final db = ref.watch(firebaseDatabaseProvider);
  return db
      .ref('orders')
      .orderByChild('customer_id')
      .equalTo(userId)
      .onValue
      .map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <OrderModel>[];
    final list = <OrderModel>[];
    for (final entry in val.entries) {
      if (entry.value is! Map) continue;
      final map = Map<String, dynamic>.from(entry.value as Map);
      map['id'] ??= entry.key.toString();
      list.add(OrderModel.fromJson(map));
    }
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });
});

final orderDetailProvider =
    StreamProvider.family<OrderModel?, String>((ref, orderId) {
  final authState = ref.watch(authProvider);
  if (authState.user == null || Firebase.apps.isEmpty) {
    if (kDebugMode && AppConfig.enableDemoAuth) {
      return Stream.value(
          ref.watch(demoDataServiceProvider).getCustomerOrderById(orderId));
    }
    return Stream.value(null);
  }

  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('orders/$orderId').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return null;
    final map = Map<String, dynamic>.from(val);
    map['id'] ??= orderId;
    return OrderModel.fromJson(map);
  });
});
