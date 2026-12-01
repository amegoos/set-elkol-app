import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:set_elkol_app/core/data/demo_data_service.dart';
import 'package:set_elkol_app/core/domain/entities/address.dart';
import 'package:set_elkol_app/core/domain/entities/promo_code.dart';
import 'package:set_elkol_app/core/domain/entities/support_ticket.dart';
import 'package:set_elkol_app/core/domain/entities/user_profile.dart';
import 'package:set_elkol_app/core/localization/app_localizations.dart';
import 'package:set_elkol_app/core/providers/shared_preferences_provider.dart';
import 'package:set_elkol_app/core/services/app_settings_service.dart';
import 'package:set_elkol_app/core/services/promo_service.dart';
import 'package:set_elkol_app/core/services/support_service.dart';
import 'package:set_elkol_app/core/theme/app_theme.dart';
import 'package:set_elkol_app/features/admin/presentation/providers/admin_providers.dart';
import 'package:set_elkol_app/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/auth_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/phone_login_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/role_select_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/providers/address_providers.dart';
import 'package:set_elkol_app/features/customer/presentation/providers/customer_providers.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/add_edit_address_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/addresses_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/cart_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/checkout_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/edit_profile_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/favorites_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/home_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/orders_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/product_detail_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/profile_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/rate_review_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/search_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/support_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/vendor_detail_screen.dart';
import 'package:set_elkol_app/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/providers/vendor_providers.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/add_edit_product_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_biz_profile_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_dashboard_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_earnings_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_orders_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_products_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_setup_screen.dart';

void main() {
  late SharedPreferences prefs;
  late Directory hiveDir;
  final demo = DemoDataService.instance;

  setUpAll(() async {
    HttpOverrides.global = _TestImageHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    hiveDir = await Directory.systemTemp.createTemp('setelkol_qa_hive_');
    Hive.init(hiveDir.path);
    await Hive.openBox<String>('cart_box');
    await Hive.openBox<String>('search_history_box');
  });

  tearDownAll(() async {
    HttpOverrides.global = null;
    await Hive.close();
    if (hiveDir.existsSync()) {
      hiveDir.deleteSync(recursive: true);
    }
  });

  List<Override> buildOverrides({UserRole role = UserRole.customer}) {
    final profile = UserProfile(
      id: role == UserRole.vendor
          ? 'vendor-1'
          : (role == UserRole.admin ? 'admin-1' : 'cust-1'),
      name: role == UserRole.vendor
          ? 'مطبخ أم أحمد البيتي'
          : (role == UserRole.admin ? 'إدارة ست الكل' : 'سارة محمود'),
      email: 'qa@setelkol.app',
      phone: '01012345678',
      role: role,
      governorate: 'القاهرة',
      area: 'مدينة نصر',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 11, 30),
    );

    final sampleAddr = Address(
      id: 'addr-1',
      userId: 'cust-1',
      label: 'المنزل',
      governorate: 'القاهرة',
      area: 'مدينة نصر',
      streetAddress: 'شارع عباس العقاد',
      buildingDetails: 'عمارة ١٤ دور ٤',
      latitude: 30.0561,
      longitude: 31.3301,
      isDefault: true,
      createdAt: DateTime(2026, 11, 1),
    );

    final sampleOrders = demo.customerOrders;
    final sampleVendorOrders = demo.vendorOrders;
    final sampleProducts = demo.products;
    final sampleVendors = demo.vendors;
    final sampleCategories = demo.categories;

    final cart = CartNotifier()..addItem(sampleProducts.first, quantity: 2);

    final samplePromo = PromoCode(
      id: 'promo-1',
      code: 'WELCOME10',
      type: PromoCodeType.percentage,
      value: 10,
      minOrderAmount: 100,
      maxDiscount: 50,
      isActive: true,
      validFrom: DateTime(2026, 1, 1),
      validUntil: DateTime(2027, 1, 1),
    );

    final sampleTicket = SupportTicket(
      id: 'tkt-1',
      userId: 'cust-1',
      subject: 'استفسار عن موعد التوصيل',
      status: TicketStatus.open,
      priority: TicketPriority.medium,
      createdAt: DateTime(2026, 11, 30),
      updatedAt: DateTime(2026, 11, 30),
    );

    final productsData = AsyncValue.data(sampleProducts);

    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      currentProfileProvider.overrideWith((ref) => profile),
      appSettingsProvider
          .overrideWith((ref) => Stream.value(AppSettingsService.defaultSettings)),
      bannersProvider.overrideWith((ref) => Stream.value([
            {
              'id': 'banner-1',
              'title': 'أكل بيتي سخن على أصوله',
              'subtitle': 'خصم ٢٠٪ على أول طلب',
              'is_active': true,
            }
          ])),
      categoriesProvider.overrideWith((ref) async => sampleCategories),
      vendorsProvider.overrideWith((ref) async => sampleVendors),
      vendorDetailProvider.overrideWith((ref, id) async => sampleVendors.first),
      enrichedProductsProvider.overrideWithValue(productsData),
      featuredProductsProvider.overrideWithValue(productsData),
      popularProductsProvider.overrideWithValue(productsData),
      recentProductsProvider.overrideWithValue(productsData),
      productsByCategoryProvider.overrideWith((ref, cat) => productsData),
      vendorProductsProvider.overrideWith((ref, id) => productsData),
      searchResultsProvider.overrideWithValue(productsData),
      productReviewsProvider.overrideWith((ref, id) => Stream.value([
            {
              'id': 'rev-1',
              'customer_name': 'هدير علي',
              'rating': 5,
              'comment': 'طعم بيتي ممتاز ونظافة هايلة',
              'created_at': '2026-11-30T12:00:00Z',
            }
          ])),
      favoritesProvider.overrideWithValue(AsyncValue.data([sampleProducts.first])),
      favoriteIdsProvider.overrideWith((ref) => Stream.value({sampleProducts.first.id})),
      cartProvider.overrideWith((ref) => cart),
      userAddressesProvider.overrideWith((ref) => Stream.value([sampleAddr])),
      customerOrdersProvider.overrideWith((ref) => Stream.value(sampleOrders)),
      orderDetailProvider.overrideWith((ref, id) => Stream.value(sampleOrders.first)),
      notificationsProvider.overrideWith((ref) => Stream.value([
            {
              'id': 'n-1',
              'title': 'تم قبول طلبك',
              'body': 'بدأ المطبخ في تجهيز الأكل البيتي',
              'is_read': false,
              'created_at': '2026-11-30T18:00:00Z',
            }
          ])),
      myVendorProfileProvider.overrideWith((ref) async => sampleVendors.first),
      vendorOrdersListProvider.overrideWith((ref) => Stream.value(sampleVendorOrders)),
      vendorEarningsProvider.overrideWith((ref) async => VendorEarnings(
            todayTotal: 420,
            weekTotal: 2800,
            monthTotal: 9600,
            grossTotal: 9600,
            commissionRatePercent: 10,
            commissionAmount: 960,
            netTotal: 8640,
            totalOrders: 18,
          )),
      myProductsProvider.overrideWith((ref) => Stream.value(demo.rawProducts)),
      adminUsersProvider.overrideWith((ref) => Stream.value([
            {
              'id': 'cust-1',
              'full_name': 'سارة محمود',
              'email': 'sara@example.com',
              'role': 'customer',
              'is_suspended': false,
            },
            {
              'id': 'vendor-1',
              'full_name': 'أم أحمد',
              'email': 'omahmed@example.com',
              'role': 'vendor',
              'is_suspended': false,
            },
          ])),
      adminVendorsProvider.overrideWith((ref) => Stream.value(sampleVendors)),
      adminProductsProvider.overrideWith((ref) => Stream.value(demo.rawProducts)),
      adminCategoriesProvider.overrideWith((ref) => Stream.value(sampleCategories)),
      adminOrdersProvider.overrideWith((ref) => Stream.value(sampleOrders)),
      promoServiceProvider.overrideWithValue(_FakePromoService([samplePromo])),
      supportServiceProvider.overrideWithValue(_FakeSupportService([sampleTicket])),
      mySupportTicketsProvider.overrideWith((ref) => Stream.value([sampleTicket])),
      adminPromosProvider.overrideWith((ref) async => [samplePromo]),
      adminTicketsProvider.overrideWith((ref) => Stream.value([sampleTicket])),
      adminBannersProvider.overrideWith((ref) => Stream.value([
            {
              'id': 'banner-1',
              'title': 'عرض اليوم',
              'subtitle': 'خصم خاص',
              'is_active': true,
            }
          ])),
    ];
  }

  Future<void> pumpScreenVariant(
    WidgetTester tester,
    Widget screen, {
    required Locale locale,
    required ThemeMode themeMode,
    required Size size,
    UserRole role = UserRole.customer,
  }) async {
    tester.view.physicalSize = Size(size.width * 2, size.height * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ProviderScope(
        overrides: buildOverrides(role: role),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          locale: locale,
          supportedLocales: AppLocalizationConfig.supportedLocales,
          localizationsDelegates: AppLocalizationConfig.delegates,
          home: screen,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  }

  final matrix = <({Locale locale, ThemeMode mode, Size size, String label})>[
    (
      locale: const Locale('ar'),
      mode: ThemeMode.light,
      size: const Size(320, 568),
      label: 'AR Light 320x568',
    ),
    (
      locale: const Locale('ar'),
      mode: ThemeMode.dark,
      size: const Size(390, 844),
      label: 'AR Dark 390x844',
    ),
    (
      locale: const Locale('en'),
      mode: ThemeMode.dark,
      size: const Size(320, 568),
      label: 'EN Dark 320x568',
    ),
    (
      locale: const Locale('en'),
      mode: ThemeMode.light,
      size: const Size(412, 915),
      label: 'EN Light 412x915',
    ),
  ];

  group('Phase 12 Customer, Auth, Vendor & Admin Responsive UI Matrix', () {
    for (final v in matrix) {
      testWidgets('Auth & Core Customer screens render overflow-free [${v.label}]',
          (tester) async {
        await pumpScreenVariant(tester, const AuthScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const PhoneLoginScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const RoleSelectScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const ForgotPasswordScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const HomeScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const SearchScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
      });

      testWidgets('Customer Detail, Cart, Checkout & Account screens [${v.label}]',
          (tester) async {
        final firstProd = demo.products.first;
        final firstOrder = demo.customerOrders.first;
        await pumpScreenVariant(
            tester,
            ProductDetailScreen(
              productId: firstProd.id,
              vendorId: firstProd.vendorId,
            ),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size);
        await pumpScreenVariant(
            tester, VendorDetailScreen(vendorId: firstProd.vendorId),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const CartScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const CheckoutScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const OrdersScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const AddressesScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const AddEditAddressScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const EditProfileScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(
            tester, RateReviewScreen(orderId: firstOrder.id),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const FavoritesScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const ProfileScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const SupportScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
        await pumpScreenVariant(tester, const NotificationsScreen(),
            locale: v.locale, themeMode: v.mode, size: v.size);
      });

      testWidgets('Vendor Dashboard, CRUD, Orders, Earnings & Profile [${v.label}]',
          (tester) async {
        await pumpScreenVariant(tester, const VendorDashboardScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const VendorProductsScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const AddEditProductScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const VendorOrdersScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const VendorEarningsScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const VendorBizProfileScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
        await pumpScreenVariant(tester, const VendorSetupScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.vendor);
      });

      testWidgets('Admin Dashboard switches all 7 management tabs [${v.label}]',
          (tester) async {
        await pumpScreenVariant(tester, const AdminDashboardScreen(),
            locale: v.locale,
            themeMode: v.mode,
            size: v.size,
            role: UserRole.admin);

        final tabs = find.byType(Tab);
        expect(tabs, findsNWidgets(7));
        for (int i = 0; i < 7; i++) {
          await tester.ensureVisible(tabs.at(i));
          await tester.pumpAndSettle();
          await tester.tap(tabs.at(i));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  });
}

class _TestImageHttpOverrides extends HttpOverrides {
  static final List<int> _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _MockHttpClient(_transparentPng);
  }
}

class _MockHttpClient implements HttpClient {
  _MockHttpClient(this._pngBytes);
  final List<int> _pngBytes;

  @override
  bool autoUncompress = true;

  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> open(
          String method, String host, int port, String path) async =>
      _MockHttpClientRequest(_pngBytes);

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _MockHttpClientRequest(_pngBytes);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _MockHttpClientRequest(_pngBytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePromoService extends Fake implements PromoService {
  _FakePromoService(this._promos);
  final List<PromoCode> _promos;

  @override
  Future<List<PromoCode>> getAllPromoCodes() async => _promos;
}

class _FakeSupportService extends Fake implements SupportService {
  _FakeSupportService(this._tickets);
  final List<SupportTicket> _tickets;

  @override
  Future<List<SupportTicket>> getTickets({
    String? userId,
    bool isAdmin = false,
    int limit = 60,
  }) async =>
      _tickets;
}

class _MockHttpClientRequest implements HttpClientRequest {
  _MockHttpClientRequest(this._pngBytes);
  final List<int> _pngBytes;

  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse(_pngBytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _MockHttpClientResponse(this._pngBytes);
  final List<int> _pngBytes;

  @override
  int get statusCode => 200;

  @override
  int get contentLength => _pngBytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_pngBytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
