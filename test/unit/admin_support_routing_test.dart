import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:set_elkol_app/core/constants/route_names.dart';
import 'package:set_elkol_app/core/data/demo_data_service.dart';
import 'package:set_elkol_app/core/domain/entities/promo_code.dart';
import 'package:set_elkol_app/core/domain/entities/support_ticket.dart';
import 'package:set_elkol_app/core/domain/entities/user_profile.dart';
import 'package:set_elkol_app/core/localization/app_localizations.dart';
import 'package:set_elkol_app/core/routing/router.dart';
import 'package:set_elkol_app/core/services/app_settings_service.dart';
import 'package:set_elkol_app/core/services/promo_service.dart';
import 'package:set_elkol_app/core/services/support_service.dart';
import 'package:set_elkol_app/core/theme/app_theme.dart';
import 'package:set_elkol_app/features/admin/presentation/providers/admin_providers.dart';
import 'package:set_elkol_app/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/access_denied_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/support_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/ticket_conversation_screen.dart';

class _TestSupportService extends Fake implements SupportService {
  final List<SupportTicket> _tickets = [
    SupportTicket(
      id: 'tkt-cust-1',
      ticketNumber: 'TKT-C10001',
      userId: 'cust-1',
      userRole: 'customer',
      userName: 'سارة محمود',
      userEmail: 'sara@example.com',
      category: SupportCategory.orderIssue,
      subject: 'استفسار عن موعد التوصيل',
      orderId: 'ORD-101',
      status: TicketStatus.inProgress,
      lastMessage: 'جاري المتابعة مع المندوب',
      lastSenderIsAdmin: true,
      unreadByUser: 1,
      unreadByAdmin: 0,
      createdAt: DateTime(2026, 12, 1, 9, 0),
      updatedAt: DateTime(2026, 12, 1, 9, 15),
    ),
    SupportTicket(
      id: 'tkt-vend-1',
      ticketNumber: 'TKT-V20002',
      userId: 'vendor-1',
      userRole: 'vendor',
      userName: 'مطبخ أم أحمد',
      userEmail: 'omahmed@example.com',
      category: SupportCategory.vendorSupport,
      subject: 'تحديث بيانات المطبخ',
      status: TicketStatus.open,
      lastMessage: 'يرجى مراجعة التوثيق',
      lastSenderIsAdmin: false,
      unreadByAdmin: 1,
      unreadByUser: 0,
      createdAt: DateTime(2026, 12, 1, 10, 0),
      updatedAt: DateTime(2026, 12, 1, 10, 5),
    ),
  ];

  final Map<String, List<SupportMessage>> _messages = {
    'tkt-cust-1': [
      SupportMessage(
        id: 'm1',
        ticketId: 'tkt-cust-1',
        senderId: 'cust-1',
        senderName: 'سارة محمود',
        senderRole: 'customer',
        message: 'أين الطلب رقم ORD-101؟',
        isFromAdmin: false,
        createdAt: DateTime(2026, 12, 1, 9, 0),
      ),
      SupportMessage(
        id: 'm2',
        ticketId: 'tkt-cust-1',
        senderId: 'admin-1',
        senderName: 'إدارة ست الكل',
        senderRole: 'admin',
        message: 'جاري المتابعة مع المندوب وسيصلك خلال ١٠ دقائق.',
        isFromAdmin: true,
        createdAt: DateTime(2026, 12, 1, 9, 15),
      ),
    ],
    'tkt-vend-1': [
      SupportMessage(
        id: 'm3',
        ticketId: 'tkt-vend-1',
        senderId: 'vendor-1',
        senderName: 'مطبخ أم أحمد',
        senderRole: 'vendor',
        message: 'نرجو تفعيل التوثيق لمطبخنا.',
        isFromAdmin: false,
        createdAt: DateTime(2026, 12, 1, 10, 0),
      ),
    ],
  };

  @override
  Future<void> markTicketRead({
    required String ticketId,
    required bool asAdmin,
  }) async {}

  @override
  Future<bool> sendMessage({
    required String ticketId,
    required String senderId,
    required String message,
    String? senderName,
    String? senderRole,
    bool isFromAdmin = false,
    TicketStatus? nextStatusIfAdmin,
  }) async {
    _messages.putIfAbsent(ticketId, () => []).add(
          SupportMessage(
            id: 'msg-${DateTime.now().millisecondsSinceEpoch}',
            ticketId: ticketId,
            senderId: senderId,
            senderName: senderName,
            senderRole: senderRole ?? 'customer',
            message: message,
            isFromAdmin: isFromAdmin,
            createdAt: DateTime.now(),
          ),
        );
    return true;
  }

  @override
  Future<bool> updateTicketStatus(String ticketId, TicketStatus status) async {
    return true;
  }
}

class _FakePromoSvc extends Fake implements PromoService {
  @override
  Future<List<PromoCode>> getAllPromoCodes() async => const [];
}

Widget _wrapTest(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizationConfig.supportedLocales,
      localizationsDelegates: AppLocalizationConfig.delegates,
      home: child,
    ),
  );
}

void main() {
  group('Admin Authentication & Fail-Closed Role Routing Tests', () {
    test('1-2. Official admin account with verified admin role ALWAYS routes to AdminDashboard (never Customer Home or Vendor Dashboard)', () {
      final adminProfile = UserProfile(
        id: 'R60tt35g98a7IxcWYFhvQN8E7vQ2',
        name: 'إدارة ست الكل',
        email: 'setelkol.support@gmail.com',
        role: UserRole.admin,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final state = AuthState(
        status: AuthStatus.authenticated,
        profile: adminProfile,
      );

      for (final loc in [
        RouteNames.splash,
        RouteNames.login,
        RouteNames.resolvingRole,
        RouteNames.customerHome,
        RouteNames.vendorDashboard,
      ]) {
        final target = evaluateAuthRedirect(
          authState: state,
          matchedLocation: loc,
          uri: Uri.parse(loc),
        );
        expect(target, equals(RouteNames.adminDashboard),
            reason: 'Location $loc must redirect verified Admin to AdminDashboard');
      }
    });

    test('Safe role-resolution gate holds navigation on /resolving-role until verified', () {
      const resolving = AuthState(status: AuthStatus.resolvingRole);
      expect(
        evaluateAuthRedirect(
          authState: resolving,
          matchedLocation: RouteNames.customerHome,
          uri: Uri.parse(RouteNames.customerHome),
        ),
        equals(RouteNames.resolvingRole),
      );
      expect(
        evaluateAuthRedirect(
          authState: resolving,
          matchedLocation: RouteNames.vendorDashboard,
          uri: Uri.parse(RouteNames.vendorDashboard),
        ),
        equals(RouteNames.resolvingRole),
      );
    });

    test('Official admin email WITHOUT verified server claim hits AccessDenied (never Home or Vendor)', () {
      const denied = AuthState(status: AuthStatus.accessDenied);
      expect(
        evaluateAuthRedirect(
          authState: denied,
          matchedLocation: RouteNames.login,
          uri: Uri.parse(RouteNames.login),
        ),
        equals(RouteNames.accessDenied),
      );

      // Even if forged profile with official email & non-admin role slipped in, fail closed to AccessDenied
      final unverifiedProfile = UserProfile(
        id: 'u-unverified',
        name: 'Unverified',
        email: 'setelkol.support@gmail.com',
        role: UserRole.customer,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(
        evaluateAuthRedirect(
          authState: AuthState(
              status: AuthStatus.authenticated, profile: unverifiedProfile),
          matchedLocation: RouteNames.customerHome,
          uri: Uri.parse(RouteNames.customerHome),
        ),
        equals(RouteNames.accessDenied),
      );
    });

    test('3-4. Normal Customer and Vendor are denied access to AdminDashboard', () {
      final customer = UserProfile(
        id: 'cust-1',
        name: 'سارة',
        email: 'sara@example.com',
        role: UserRole.customer,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final vendor = UserProfile(
        id: 'vend-1',
        name: 'أم أحمد',
        email: 'vendor@example.com',
        role: UserRole.vendor,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      expect(
        evaluateAuthRedirect(
          authState:
              AuthState(status: AuthStatus.authenticated, profile: customer),
          matchedLocation: RouteNames.adminDashboard,
          uri: Uri.parse(RouteNames.adminDashboard),
        ),
        equals(RouteNames.accessDenied),
      );
      expect(
        evaluateAuthRedirect(
          authState:
              AuthState(status: AuthStatus.authenticated, profile: vendor),
          matchedLocation: RouteNames.adminDashboard,
          uri: Uri.parse(RouteNames.adminDashboard),
        ),
        equals(RouteNames.accessDenied),
      );
    });
  });

  group('Support Ticket System & Admin Support Inbox UI Tests', () {
    testWidgets('AccessDeniedScreen renders clear unauthorized notice',
        (tester) async {
      await tester.pumpWidget(
        _wrapTest(const AccessDeniedScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('غير مصرح بالوصول إلى لوحة الإدارة'), findsOneWidget);
      expect(find.text('إعادة التحقق من الصلاحيات'), findsOneWidget);
    });

    testWidgets(
        'Customer SupportScreen shows ticket form, category selector & persisted Admin reply badge',
        (tester) async {
      final svc = _TestSupportService();
      final custProfile = UserProfile(
        id: 'cust-1',
        name: 'سارة محمود',
        email: 'sara@example.com',
        role: UserRole.customer,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        _wrapTest(
          const SupportScreen(),
          overrides: [
            currentProfileProvider.overrideWith((ref) => custProfile),
            supportServiceProvider.overrideWithValue(svc),
            mySupportTicketsProvider
                .overrideWith((ref) => Stream.value([svc._tickets.first])),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Verifies in-app ticket UI + NO mailto Gmail send button
      expect(find.text('إرسال إيميل (Gmail)'), findsNothing);
      // Appears both in category selector chip and in the rendered ticket card
      expect(find.text('مشكلة في طلب'), findsNWidgets(2));
      final ticketCard = find.text('TKT-C10001 • استفسار عن موعد التوصيل');
      await tester.ensureVisible(ticketCard);
      await tester.pumpAndSettle();
      expect(ticketCard, findsOneWidget);
      expect(find.text('رد جديد من الإدارة (1)'), findsOneWidget);
    });

    testWidgets('TicketConversationScreen displays Admin reply & full history',
        (tester) async {
      final svc = _TestSupportService();
      final custProfile = UserProfile(
        id: 'cust-1',
        name: 'سارة محمود',
        email: 'sara@example.com',
        role: UserRole.customer,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        _wrapTest(
          const TicketConversationScreen(ticketId: 'tkt-cust-1'),
          overrides: [
            currentProfileProvider.overrideWith((ref) => custProfile),
            supportServiceProvider.overrideWithValue(svc),
            ticketDetailStreamProvider.overrideWith(
                (ref, id) => Stream.value(svc._tickets.first)),
            ticketMessagesStreamProvider.overrideWith(
                (ref, id) => Stream.value(svc._messages['tkt-cust-1']!)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TKT-C10001'), findsOneWidget);
      expect(find.text('أين الطلب رقم ORD-101؟'), findsOneWidget);
      expect(
          find.text('جاري المتابعة مع المندوب وسيصلك خلال ١٠ دقائق.'),
          findsOneWidget);
    });

    testWidgets(
        'Admin Support Inbox shows both Customer & Vendor tickets and supports role/status filtering',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final svc = _TestSupportService();
      final demo = DemoDataService.instance;
      final adminProfile = UserProfile(
        id: 'admin-1',
        name: 'إدارة ست الكل',
        email: 'setelkol.support@gmail.com',
        role: UserRole.admin,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        _wrapTest(
          const AdminDashboardScreen(),
          overrides: [
            currentProfileProvider.overrideWith((ref) => adminProfile),
            appSettingsProvider.overrideWith(
                (ref) => Stream.value(AppSettingsService.defaultSettings)),
            adminUsersProvider.overrideWith((ref) => Stream.value(const [])),
            adminVendorsProvider.overrideWith((ref) => Stream.value(demo.vendors)),
            adminProductsProvider.overrideWith((ref) => Stream.value(demo.rawProducts)),
            adminCategoriesProvider.overrideWith((ref) => Stream.value(demo.categories)),
            adminOrdersProvider.overrideWith((ref) => Stream.value(demo.customerOrders)),
            promoServiceProvider.overrideWithValue(_FakePromoSvc()),
            adminPromosProvider.overrideWith((ref) async => const []),
            adminBannersProvider.overrideWith((ref) => Stream.value(const [])),
            supportServiceProvider.overrideWithValue(svc),
            adminTicketsProvider.overrideWith((ref) => Stream.value(svc._tickets)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Support Inbox tab (index 4)
      final inboxTab = find.text('صندوق الدعم');
      await tester.ensureVisible(inboxTab);
      await tester.tap(inboxTab);
      await tester.pumpAndSettle();

      // Both Customer & Vendor tickets appear in Admin Support Inbox
      await tester.scrollUntilVisible(
        find.text('TKT-C10001 • استفسار عن موعد التوصيل'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('TKT-C10001 • استفسار عن موعد التوصيل'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('TKT-V20002 • تحديث بيانات المطبخ'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('TKT-V20002 • تحديث بيانات المطبخ'), findsOneWidget);

      // Filter to Vendors only
      final vendorChip = find.text('الطاهيات / البائعين');
      await tester.ensureVisible(vendorChip);
      await tester.tap(vendorChip);
      await tester.pumpAndSettle();
      expect(find.text('TKT-C10001 • استفسار عن موعد التوصيل'), findsNothing);
      expect(find.text('TKT-V20002 • تحديث بيانات المطبخ'), findsOneWidget);
    });
  });
}
