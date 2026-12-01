import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:set_elkol_app/core/config/app_config.dart';
import 'package:set_elkol_app/core/domain/entities/order_model.dart';
import 'package:set_elkol_app/core/domain/entities/product.dart';
import 'package:set_elkol_app/core/services/location_service.dart';
import 'package:set_elkol_app/features/customer/presentation/providers/customer_providers.dart';
import 'package:set_elkol_app/features/vendor/presentation/providers/vendor_providers.dart';

void main() {
  group('Security & Business Logic Regression Tests', () {
    test('AppConfig disables demo auth bypass by default', () {
      expect(AppConfig.enableDemoAuth, isFalse);
      expect(AppConfig.firebaseProjectId, equals('set-elkol'));
    });

    test('CartNotifier persists across restarts and enforces stock & deletion limits',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final now = DateTime.now();
      final validMeal = Product(
        id: 'meal-active-1',
        vendorId: 'vendor-1',
        categoryId: 'cat-3',
        name: 'طاجن بامية',
        price: 150,
        discountPrice: 130,
        availableQuantity: 3,
        isAvailable: true,
        isFeatured: false,
        isVegetarian: false,
        isSpicy: false,
        additionalImages: const [],
        createdAt: now,
        updatedAt: now,
      );
      final deletedMeal = validMeal.copyWith(id: 'meal-del', isDeleted: true);
      final outOfStockMeal =
          validMeal.copyWith(id: 'meal-zero', availableQuantity: 0);

      final cart1 = CartNotifier(prefs);
      cart1.addItem(deletedMeal);
      cart1.addItem(outOfStockMeal);
      expect(cart1.state.isEmpty, isTrue);

      cart1.addItem(validMeal, quantity: 10);
      // Capped to available stock (3) and uses effective discountPrice (130)
      expect(cart1.state.totalItems, equals(3));
      expect(cart1.state.subtotal, equals(390.0));

      // Re-instantiate CartNotifier with same SharedPreferences to verify persistence
      final cart2 = CartNotifier(prefs);
      expect(cart2.state.totalItems, equals(3));
      expect(cart2.state.items['meal-active-1']?.product.name, equals('طاجن بامية'));

      // Catalog sync removes soft-deleted meal from cart automatically
      cart2.syncWithCatalog([validMeal.copyWith(isDeleted: true)]);
      expect(cart2.state.isEmpty, isTrue);
    });

    test('LocationService computes accurate Haversine distance & delivery zone check',
        () {
      final loc = LocationService();
      // Downtown Cairo (30.0444, 31.2357) <-> Nasr City (30.0561, 31.3301) ~9.2 km
      final km = loc.distanceKm(30.0444, 31.2357, 30.0561, 31.3301);
      expect(km, greaterThan(8.0));
      expect(km, lessThan(11.0));

      expect(
        loc.isWithinCoverage(
          vendorLat: 30.0444,
          vendorLng: 31.2357,
          customerLat: 30.0561,
          customerLng: 31.3301,
          radiusKm: 12.0,
        ),
        isTrue,
      );
      expect(
        loc.isWithinCoverage(
          vendorLat: 30.0444,
          vendorLng: 31.2357,
          customerLat: 31.2001, // Alexandria ~180km away
          customerLng: 29.9187,
          radiusKm: 15.0,
        ),
        isFalse,
      );
    });

    test('OrderModel safely handles Map addresses, items array, and optional real GPS',
        () {
      final orderWithoutDriver = OrderModel.fromJson({
        'id': 'ord-1',
        'order_number': 'SK-1001',
        'status': 'preparing',
        'payment_method': 'instapay',
        'payment_status': 'awaiting_verification',
        'subtotal': 200,
        'delivery_fee': 25,
        'discount_amount': 20,
        'total_amount': 205,
        'vendor_id': 'v1',
        'vendor_ids': {'v1': true, 'v2': true},
        'delivery_address': {
          'label': 'المنزل',
          'governorate': 'القاهرة',
          'area': 'المعادي',
          'street': 'شارع 9',
          'latitude': 29.9602,
          'longitude': 31.2569,
        },
        'items': [
          {
            'product_id': 'p1',
            'product_name': 'محشي كرنب',
            'vendor_id': 'v1',
            'unit_price': 120,
            'quantity': 1,
            'total_price': 120,
          },
          {
            'product_id': 'p2',
            'product_name': 'رز بلبن',
            'vendor_id': 'v2',
            'unit_price': 40,
            'quantity': 2,
            'total_price': 80,
          },
        ],
        'created_at': '2026-11-29T10:00:00Z',
      });

      expect(orderWithoutDriver.hasLiveDriverLocation, isFalse);
      expect(orderWithoutDriver.deliveryAddress, contains('المعادي'));
      expect(orderWithoutDriver.vendorIds, containsAll(['v1', 'v2']));
      expect(orderWithoutDriver.items.length, equals(2));

      final vendorOrder = VendorOrder.fromJson(orderWithoutDriver.toJson()
        ..['items'] = orderWithoutDriver.items);
      expect(vendorOrder.subtotalForVendor('v1'), equals(120.0));
      expect(vendorOrder.subtotalForVendor('v2'), equals(80.0));

      final orderWithDriver = OrderModel.fromJson({
        'id': 'ord-2',
        'status': 'out_for_delivery',
        'total_amount': 150,
        'payment_method': 'cash_on_delivery',
        'driver_location': {
          'latitude': 30.05,
          'longitude': 31.24,
          'updated_at': '2026-11-29T11:00:00Z',
        },
        'created_at': '2026-11-29T10:00:00Z',
      });
      expect(orderWithDriver.hasLiveDriverLocation, isTrue);
      expect(orderWithDriver.driverLat, equals(30.05));
    });
  });
}
