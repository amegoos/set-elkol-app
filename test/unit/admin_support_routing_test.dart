import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:set_elkol_app/core/constants/route_names.dart';
import 'package:set_elkol_app/core/data/demo_data_service.dart';
import 'package:set_elkol_app/core/domain/entities/order_model.dart';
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
import 'package:set_elkol_app/features/customer/presentation/providers/customer_providers.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/orders_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/support_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/ticket_conversation_screen.dart';

class _TestSupportService extends Fake implements SupportService {
  Map<String, dynamic>? lastCreatedTicketPayload;
  final List<SupportOutboxItem> outbox = [];
  final List<AdminAuditLog> auditLogs = [
    AdminAuditLog(
      id: 'audit-1',
      action: 'ticket_assign',
      actorUid: 'admin-1',
      actorEmail: 'setelkol.support@gmail.com',
      actorName: 'إدارة ست الكل',
      targetType: 'support_ticket',
      targetId: 'tkt-vend-1',
      summary: 'Assigned TKT-V20002 to setelkol.support@gmail.com',
      timestamp: DateTime(2026, 12, 1, 10, 10),
    ),
  ];
  final List<Map<String, dynamic>> adminNotifs = [
    {
      'id': 'an-1',
      'title': 'تذكرة حرجة جديدة',
      'body': 'شكوى عاجلة في الطلب #ORD-101',
      'ticket_id': 'tkt-vend-1',
      'is_read': false,
    },
  ];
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
      priority: TicketPriority.high,
      assignedAdminId: 'admin-1',
      assignedAdminName: 'إدارة ست الكل',
      assignedAdminEmail: 'setelkol.support@gmail.com',
      firstResponseAt: DateTime(2026, 12, 1, 9, 15),
      firstResponseMs: 900000,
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
      priority: TicketPriority.critical,
      firstResponseDueAt: DateTime(2025, 1, 1),
      resolutionDueAt: DateTime(2025, 1, 2),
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
    String? attachmentUrl,
    String? attachmentPath,
    String? clientRequestId,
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
            attachmentUrl: attachmentUrl,
            attachmentPath: attachmentPath,
            clientRequestId: clientRequestId,
            createdAt: DateTime.now(),
          ),
        );
    return true;
  }

  @override
  Future<SupportActionResult> sendMessageWithResult({
    required String ticketId,
    required String senderId,
    required String message,
    String? senderName,
    String? senderRole,
    bool isFromAdmin = false,
    TicketStatus? nextStatusIfAdmin,
    Uint8List? pendingAttachmentBytes,
    String? pendingAttachmentFileName,
    String? attachmentOwnerUid,
    String? attachmentUrl,
    String? attachmentPath,
    String? clientRequestId,
    bool queueIfOffline = true,
  }) async {
    await sendMessage(
      ticketId: ticketId,
      senderId: senderId,
      message: message,
      senderName: senderName,
      senderRole: senderRole,
      isFromAdmin: isFromAdmin,
      nextStatusIfAdmin: nextStatusIfAdmin,
      attachmentUrl: attachmentUrl,
      attachmentPath: attachmentPath,
      clientRequestId: clientRequestId,
    );
    return const SupportActionResult(ok: true);
  }

  @override
  Future<SupportActionResult> createTicketWithResult({
    required String userId,
    required String subject,
    required String initialMessage,
    String userRole = 'customer',
    String? userName,
    String? userEmail,
    SupportCategory category = SupportCategory.general,
    TicketPriority priority = TicketPriority.normal,
    String? orderId,
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
    Uint8List? pendingAttachmentBytes,
    String? pendingAttachmentFileName,
    String? attachmentUrl,
    String? attachmentPath,
    String? clientRequestId,
    bool queueIfOffline = true,
  }) async {
    lastCreatedTicketPayload = {
      'userId': userId,
      'subject': subject,
      'initialMessage': initialMessage,
      'orderId': orderId,
      'orderNumber': orderNumber,
      'productId': productId,
      'productName': productName,
      'orderItemsSummary': orderItemsSummary,
      'vendorId': vendorId,
      'vendorName': vendorName,
    };
    return SupportActionResult(ok: true, ticket: _tickets.first);
  }

  @override
  List<SupportOutboxItem> readOutbox({String? filterUserId}) => outbox;

  @override
  Future<SupportActionResult> retryOutboxItem(SupportOutboxItem item) async {
    outbox.removeWhere((e) => e.localId == item.localId);
    return const SupportActionResult(ok: true);
  }

  @override
  Future<bool> assignTicket({
    required String ticketId,
    required String assigneeUid,
  }) async =>
      true;

  @override
  Future<bool> updateTicketPriority(
    String ticketId,
    TicketPriority priority,
  ) async =>
      true;

  @override
  Stream<List<Map<String, dynamic>>> watchAdminNotifications() =>
      Stream.value(adminNotifs);

  @override
  Stream<List<AdminAuditLog>> watchAdminAuditLogs({int limit = 100}) =>
      Stream.value(auditLogs);

  @override
  Future<List<AuthorizedAdminSummary>> fetchAuthorizedAdmins() async => const [
        AuthorizedAdminSummary(
          uid: 'admin-1',
          name: 'إدارة ست الكل',
          email: 'setelkol.support@gmail.com',
        ),
      ];

  @override
  Future<void> markAdminNotificationRead(String notificationId) async {}

  @override
  Future<void> markAllAdminNotificationsRead(List<String> ids) async {}

  @override
  String newClientRequestId() =>
      'req-test-${DateTime.now().microsecondsSinceEpoch}';

  @override
  Future<List<SupportTicket>> getTickets({
    String? userId,
    bool isAdmin = false,
    int limit = 60,
  }) async =>
      _tickets;

  @override
  Stream<SupportTicket?> watchTicket(String ticketId) {
    for (final t in _tickets) {
      if (t.id == ticketId) return Stream.value(t);
    }
    return Stream.value(null);
  }

  @override
  Stream<List<SupportMessage>> watchMessages(String ticketId,
          {int limit = 80}) =>
      Stream.value(_messages[ticketId] ?? const []);

  @override
  Future<bool> updateTicketStatus(String ticketId, TicketStatus status) async {
    return true;
  }
}

class _FakePromoSvc extends Fake implements PromoService {
  @override
  Future<List<PromoCode>> getAllPromoCodes() async => const [];
}

class _FakeAdminControlSvc extends Fake implements AdminControlService {
  final List<({String uid, String? currentAdminUid, String role})> deletedCalls =
      [];

  @override
  Future<DeleteUserResult> deleteUserAccount({
    required String uid,
    required String? currentAdminUid,
    required String role,
  }) async {
    deletedCalls.add((
      uid: uid,
      currentAdminUid: currentAdminUid,
      role: role,
    ));
    if (currentAdminUid != null && uid == currentAdminUid) {
      return const DeleteUserResult(
        ok: false,
        errorMessage: 'لا يمكن حذف حسابك الإداري النشط.',
      );
    }
    if (role.toLowerCase() == 'admin') {
      return const DeleteUserResult(
        ok: false,
        errorMessage: 'لا يمكن حذف حسابات الإدارة.',
      );
    }
    return const DeleteUserResult(
      ok: true,
      authDeleted: true,
      infoMessage: 'تم حذف الحساب وتنظيف بياناته بنجاح ✓',
    );
  }
}

Widget _wrapTest(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    key: UniqueKey(),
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
        'Customer SupportScreen shows email-style UI, Gmail option & persisted Admin reply badge without ticket jargon',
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

      // Verifies clean email-style UI + official Gmail card + NO ticket priority/category clutter
      expect(find.text('البريد الإلكتروني الرسمي'), findsOneWidget);
      expect(find.text('إرسال إيميل (Gmail)'), findsOneWidget);
      expect(find.text('نسخ'), findsOneWidget);
      expect(find.text('إرسال الرسالة'), findsOneWidget);
      expect(find.text('نوع الاستفسار / الشكوى'), findsNothing);
      expect(find.text('درجة الأولوية'), findsNothing);
      for (final p in TicketPriority.values) {
        expect(find.widgetWithText(ChoiceChip, p.label(true)), findsNothing);
      }

      // Clean message history without TKT-... code prefix
      expect(find.text('TKT-C10001 • استفسار عن موعد التوصيل'), findsNothing);
      final msgCard = find.text('استفسار عن موعد التوصيل');
      await tester.ensureVisible(msgCard);
      await tester.pumpAndSettle();
      expect(msgCard, findsOneWidget);
      expect(find.text('رد جديد من الإدارة (1)'), findsOneWidget);
    });

    testWidgets('TicketConversationScreen displays Admin reply & clean history',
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

      // Customer conversation hides internal ticket/SLA jargon
      expect(find.text('TKT-C10001'), findsNothing);
      expect(find.text('استفسار عن موعد التوصيل'), findsWidgets);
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

      final verticalInboxScroll = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first;

      // Both Customer & Vendor tickets appear in Admin Support Inbox
      await tester.scrollUntilVisible(
        find.text('TKT-C10001 • استفسار عن موعد التوصيل'),
        200,
        scrollable: verticalInboxScroll,
      );
      expect(find.text('TKT-C10001 • استفسار عن موعد التوصيل'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('TKT-V20002 • تحديث بيانات المطبخ'),
        200,
        scrollable: verticalInboxScroll,
      );
      expect(find.text('TKT-V20002 • تحديث بيانات المطبخ'), findsOneWidget);

      // Filter to Vendors only (scroll ListView back to top so TabBar never overlaps ChoiceChip)
      await tester.drag(verticalInboxScroll, const Offset(0, 800));
      await tester.pumpAndSettle();
      final vendorChip = find.text('الطاهيات / البائعين');
      await tester.ensureVisible(vendorChip);
      await tester.tap(vendorChip);
      await tester.pumpAndSettle();
      expect(find.text('TKT-C10001 • استفسار عن موعد التوصيل'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('TKT-V20002 • تحديث بيانات المطبخ'),
        200,
        scrollable: verticalInboxScroll,
      );
      expect(find.text('TKT-V20002 • تحديث بيانات المطبخ'), findsOneWidget);
    });

    test('Extended Priority, SLA Overdue, Outbox serialization & Analytics calculation', () {
      expect(TicketPriority.fromString('low'), TicketPriority.low);
      expect(TicketPriority.fromString('medium'), TicketPriority.normal);
      expect(TicketPriority.fromString('normal'), TicketPriority.normal);
      expect(TicketPriority.fromString('high'), TicketPriority.high);
      expect(TicketPriority.fromString('urgent'), TicketPriority.critical);
      expect(TicketPriority.fromString('critical'), TicketPriority.critical);

      final now = DateTime(2026, 12, 1, 14, 0);
      final svc = _TestSupportService();
      final overdueTicket = svc._tickets[1]; // open, overdue due date 2025-01-01
      final onTrackTicket = svc._tickets[0]; // inProgress, firstResponseAt set
      final resolvedTicket = SupportTicket(
        id: overdueTicket.id,
        ticketNumber: overdueTicket.ticketNumber,
        userId: overdueTicket.userId,
        userRole: overdueTicket.userRole,
        userName: overdueTicket.userName,
        userEmail: overdueTicket.userEmail,
        category: overdueTicket.category,
        subject: overdueTicket.subject,
        status: TicketStatus.resolved,
        priority: overdueTicket.priority,
        firstResponseDueAt: overdueTicket.firstResponseDueAt,
        resolutionDueAt: overdueTicket.resolutionDueAt,
        createdAt: overdueTicket.createdAt,
        updatedAt: overdueTicket.updatedAt,
      );
      expect(overdueTicket.isOverdueAt(now), isTrue);
      expect(resolvedTicket.isOverdueAt(now), isFalse);

      final snap = computeSupportAnalytics([onTrackTicket, overdueTicket], now: now);
      expect(snap.total, 2);
      expect(snap.openCount, 1);
      expect(snap.inProgressCount, 1);
      expect(snap.criticalCount, 1);
      expect(snap.highCount, 1);
      expect(snap.overdueCount, 1);
      expect(snap.unassignedCount, 1);
      expect(snap.customerCount, 1);
      expect(snap.vendorCount, 1);
      expect(snap.avgFirstResponse, const Duration(minutes: 15));

      final outboxItem = SupportOutboxItem(
        localId: 'loc-1',
        clientRequestId: 'req-123',
        kind: 'create_ticket',
        userId: 'cust-1',
        message: 'رسالة محفوظة أثناء انقطاع الإنترنت',
        subject: 'طلب متأخر',
        priority: 'high',
        createdAt: DateTime(2026, 12, 1, 11, 0),
        lastError: 'network-timeout',
        retryCount: 2,
      );
      final roundTrip = SupportOutboxItem.fromJson(outboxItem.toJson());
      expect(roundTrip, outboxItem);
    });

    testWidgets(
        'OrdersScreen shows actual meal names instead of generic count, and SupportScreen pre-fills order & offline queue',
        (tester) async {
      final svc = _TestSupportService();
      final sampleOrder = OrderModel(
        id: 'ORD-777',
        orderNumber: 'SK-777',
        customerId: 'cust-1',
        vendorId: 'vendor-1',
        vendorName: 'مطبخ أم أحمد',
        subtotal: 180,
        deliveryFee: 20,
        totalAmount: 200,
        status: 'completed',
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        items: const [
          {
            'product_id': 'meal-chicken-1',
            'product_name': 'فرخة مشوية',
            'quantity': 1,
            'unit_price': 180,
          },
        ],
        createdAt: DateTime(2026, 12, 1, 12, 0),
      );

      await tester.pumpWidget(
        _wrapTest(
          const OrdersScreen(),
          overrides: [
            customerOrdersProvider
                .overrideWith((ref) => Stream.value([sampleOrder])),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('شكوى / دعم'), findsOneWidget);
      expect(find.text('فرخة مشوية'), findsOneWidget);
      expect(find.text('1 وجبة'), findsNothing);

      final outboxItem = SupportOutboxItem(
        localId: 'loc-1',
        clientRequestId: 'req-offline-1',
        kind: 'create_ticket',
        userId: 'cust-1',
        subject: 'شكوى محفوظة أوفلاين',
        message: 'بانتظار عودة الاتصال',
        createdAt: DateTime(2026, 12, 1, 12, 45),
        lastError: 'offline',
      );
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
          const SupportScreen(
            initialOrderId: 'ORD-777',
            initialCategory: SupportCategory.orderIssue,
          ),
          overrides: [
            currentProfileProvider.overrideWith((ref) => custProfile),
            supportServiceProvider.overrideWithValue(svc),
            customerOrdersProvider
                .overrideWith((ref) => Stream.value([sampleOrder])),
            orderDetailProvider('ORD-777')
                .overrideWith((ref) => Stream.value(sampleOrder)),
            mySupportTicketsProvider
                .overrideWith((ref) => Stream.value(svc._tickets)),
            mySupportOutboxProvider.overrideWith((ref) => [outboxItem]),
            firebaseOnlineProvider.overrideWith((ref) => Stream.value(false)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Pre-filled order & meal visible + NO priority chips + offline retry queue visible
      expect(find.textContaining('#SK-777 • فرخة مشوية'), findsWidgets);
      expect(find.text('المنتج / الوجبة: فرخة مشوية'), findsOneWidget);
      expect(find.text('المطبخ: مطبخ أم أحمد'), findsOneWidget);
      for (final p in TicketPriority.values) {
        expect(find.widgetWithText(ChoiceChip, p.label(true)), findsNothing);
      }
      expect(find.textContaining('عناصر بانتظار إعادة الإرسال'), findsOneWidget);
      expect(find.text('شكوى محفوظة أوفلاين'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
    });

    testWidgets(
        'Admin Support Inbox shows Analytics/SLA metrics, Overdue badge, Audit Logs sheet & Notification bell',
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
            adminNotificationsProvider
                .overrideWith((ref) => Stream.value(svc.adminNotifs)),
            adminAuditLogsProvider
                .overrideWith((ref) => Stream.value(svc.auditLogs)),
            authorizedAdminsProvider
                .overrideWith((ref) => svc.fetchAuthorizedAdmins()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // AppBar notification bell present
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);

      // Switch to Support Inbox tab
      final inboxTab = find.text('صندوق الدعم');
      await tester.ensureVisible(inboxTab);
      await tester.tap(inboxTab);
      await tester.pumpAndSettle();

      expect(
        find.text('مؤشرات الأداء والتشغيل (SLA & Analytics)'),
        findsOneWidget,
      );

      final verticalInboxScroll = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('متأخرة SLA'),
        200,
        scrollable: verticalInboxScroll,
      );
      expect(find.text('متأخرة SLA'), findsOneWidget);

      // Scroll back to header and open Immutable Audit Logs bottom sheet
      await tester.scrollUntilVisible(
        find.byIcon(Icons.history_edu_rounded),
        -200,
        scrollable: verticalInboxScroll,
      );
      await tester.tap(find.byIcon(Icons.history_edu_rounded));
      await tester.pumpAndSettle();
      expect(
        find.text('سجل تدقيق الإدارة (غير قابل للتعديل)'),
        findsOneWidget,
      );
      expect(find.text('ticket_assign'), findsOneWidget);
    });

    testWidgets(
        'Admin Inbox & Conversation resolve actual Meal/Order/Vendor even for legacy incomplete tickets',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final svc = _TestSupportService();
      final legacyTicket = SupportTicket(
        id: 'tkt-legacy-1',
        ticketNumber: 'TKT-L100',
        userId: 'cust-1',
        userRole: 'customer',
        userName: 'عميلة ست الكل',
        userEmail: 'cust@example.com',
        category: SupportCategory.orderIssue,
        subject: 'الطلب فيه مشكلة',
        orderId: 'ORD-LEGACY',
        vendorId: 'vendor-1',
        status: TicketStatus.open,
        priority: TicketPriority.normal,
        lastMessage: 'الفرخة وصلت باردة ومش مستوية',
        lastSenderIsAdmin: false,
        unreadByAdmin: 1,
        unreadByUser: 0,
        createdAt: DateTime(2026, 12, 2, 11, 0),
        updatedAt: DateTime(2026, 12, 2, 11, 0),
      );
      svc._tickets.insert(0, legacyTicket);
      svc._messages['tkt-legacy-1'] = [
        SupportMessage(
          id: 'm-leg-1',
          ticketId: 'tkt-legacy-1',
          senderId: 'cust-1',
          senderName: 'عميلة ست الكل',
          senderRole: 'customer',
          message: 'الفرخة وصلت باردة ومش مستوية',
          isFromAdmin: false,
          createdAt: DateTime(2026, 12, 2, 11, 0),
        ),
      ];

      final legacyOrder = OrderModel(
        id: 'ORD-LEGACY',
        orderNumber: 'SK-8899',
        customerId: 'cust-1',
        vendorId: 'vendor-1',
        vendorName: 'مطبخ أم أحمد',
        subtotal: 220,
        deliveryFee: 20,
        totalAmount: 240,
        status: 'delivered',
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        items: const [
          {
            'product_id': 'prod-chicken',
            'product_name': 'فرخة مشوية',
            'quantity': 1,
            'unit_price': 220,
          },
        ],
        createdAt: DateTime(2026, 12, 2, 10, 0),
      );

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
            adminVendorsProvider
                .overrideWith((ref) => Stream.value(demo.vendors)),
            adminProductsProvider
                .overrideWith((ref) => Stream.value(demo.rawProducts)),
            adminCategoriesProvider
                .overrideWith((ref) => Stream.value(demo.categories)),
            adminOrdersProvider
                .overrideWith((ref) => Stream.value([legacyOrder])),
            promoServiceProvider.overrideWithValue(_FakePromoSvc()),
            adminPromosProvider.overrideWith((ref) async => const []),
            adminBannersProvider.overrideWith((ref) => Stream.value(const [])),
            supportServiceProvider.overrideWithValue(svc),
            adminTicketsProvider
                .overrideWith((ref) => Stream.value(svc._tickets)),
            adminNotificationsProvider
                .overrideWith((ref) => Stream.value(svc.adminNotifs)),
            adminAuditLogsProvider
                .overrideWith((ref) => Stream.value(svc.auditLogs)),
            authorizedAdminsProvider
                .overrideWith((ref) => svc.fetchAuthorizedAdmins()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final inboxTab = find.text('صندوق الدعم');
      await tester.ensureVisible(inboxTab);
      await tester.pumpAndSettle();
      await tester.tap(inboxTab);
      await tester.pumpAndSettle();

      final verticalInboxScroll = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('المنتج / الوجبة: فرخة مشوية'),
        200,
        scrollable: verticalInboxScroll,
      );
      expect(find.text('المنتج / الوجبة: فرخة مشوية'), findsOneWidget);
      expect(
        find.text('الطلب: #SK-8899 • المطبخ: مطبخ أم أحمد'),
        findsOneWidget,
      );
      expect(
        find.text('المشكلة: الفرخة وصلت باردة ومش مستوية'),
        findsOneWidget,
      );

      // Admin opens conversation: resolved product & order show both in header & complaint bubble
      await tester.pumpWidget(
        _wrapTest(
          const TicketConversationScreen(
            ticketId: 'tkt-legacy-1',
            isAdminView: true,
          ),
          overrides: [
            currentProfileProvider.overrideWith((ref) => adminProfile),
            supportServiceProvider.overrideWithValue(svc),
            adminOrdersProvider
                .overrideWith((ref) => Stream.value([legacyOrder])),
            adminVendorsProvider
                .overrideWith((ref) => Stream.value(demo.vendors)),
            orderDetailProvider('ORD-LEGACY')
                .overrideWith((ref) => Stream.value(legacyOrder)),
            ticketDetailStreamProvider('tkt-legacy-1')
                .overrideWith((ref) => Stream.value(legacyTicket)),
            ticketMessagesStreamProvider('tkt-legacy-1').overrideWith(
                (ref) => Stream.value(svc._messages['tkt-legacy-1']!)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('المنتج / الوجبة: فرخة مشوية'), findsOneWidget);
      expect(find.text('المنتج: فرخة مشوية • #SK-8899'), findsOneWidget);
      expect(find.text('الفرخة وصلت باردة ومش مستوية'), findsOneWidget);
    });

    testWidgets(
        'Admin Users tab protects own/admin accounts and deletes Customer/Vendor after confirmation',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final svc = _TestSupportService();
      final fakeAdminCtrl = _FakeAdminControlSvc();
      final demo = DemoDataService.instance;
      final adminProfile = UserProfile(
        id: 'admin-1',
        name: 'إدارة ست الكل',
        email: 'setelkol.support@gmail.com',
        role: UserRole.admin,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final usersList = <Map<String, dynamic>>[
        {
          'id': 'admin-1',
          'full_name': 'إدارة ست الكل',
          'email': 'setelkol.support@gmail.com',
          'role': 'admin',
        },
        {
          'id': 'cust-del-1',
          'full_name': 'منى عميلة',
          'email': 'mona@example.com',
          'role': 'customer',
        },
        {
          'id': 'vend-del-1',
          'full_name': 'مطبخ سلوى',
          'email': 'salwa@example.com',
          'role': 'vendor',
        },
      ];

      await tester.pumpWidget(
        _wrapTest(
          const AdminDashboardScreen(),
          overrides: [
            currentProfileProvider.overrideWith((ref) => adminProfile),
            adminControlServiceProvider.overrideWithValue(fakeAdminCtrl),
            appSettingsProvider.overrideWith(
                (ref) => Stream.value(AppSettingsService.defaultSettings)),
            adminUsersProvider
                .overrideWith((ref) => Stream.value(usersList)),
            adminVendorsProvider
                .overrideWith((ref) => Stream.value(demo.vendors)),
            adminProductsProvider
                .overrideWith((ref) => Stream.value(demo.rawProducts)),
            adminCategoriesProvider
                .overrideWith((ref) => Stream.value(demo.categories)),
            adminOrdersProvider
                .overrideWith((ref) => Stream.value(const [])),
            promoServiceProvider.overrideWithValue(_FakePromoSvc()),
            adminPromosProvider.overrideWith((ref) async => const []),
            adminBannersProvider.overrideWith((ref) => Stream.value(const [])),
            supportServiceProvider.overrideWithValue(svc),
            adminTicketsProvider
                .overrideWith((ref) => Stream.value(const [])),
            adminNotificationsProvider
                .overrideWith((ref) => Stream.value(const [])),
            adminAuditLogsProvider
                .overrideWith((ref) => Stream.value(const [])),
            authorizedAdminsProvider
                .overrideWith((ref) => svc.fetchAuthorizedAdmins()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final usersTab = find.text('العملاء والمستخدمون');
      await tester.ensureVisible(usersTab);
      await tester.pumpAndSettle();
      await tester.tap(usersTab);
      await tester.pumpAndSettle();

      // Own admin account has "حسابك" badge and NO delete button
      expect(find.text('حسابك'), findsOneWidget);
      expect(find.byKey(const ValueKey('delete_user_admin-1')), findsNothing);

      // Customer & vendor accounts have delete buttons
      final custDeleteBtn =
          find.byKey(const ValueKey('delete_user_cust-del-1'));
      expect(custDeleteBtn, findsOneWidget);
      expect(
          find.byKey(const ValueKey('delete_user_vend-del-1')), findsOneWidget);

      await tester.tap(custDeleteBtn);
      await tester.pumpAndSettle();

      // Confirmation dialog shown
      expect(find.text('تأكيد حذف الحساب'), findsOneWidget);
      await tester.tap(find.text('حذف الحساب'));
      await tester.pumpAndSettle();

      expect(fakeAdminCtrl.deletedCalls.length, 1);
      expect(fakeAdminCtrl.deletedCalls.first.uid, 'cust-del-1');
      expect(fakeAdminCtrl.deletedCalls.first.currentAdminUid, 'admin-1');
      expect(fakeAdminCtrl.deletedCalls.first.role, 'customer');

      // Removed immediately from list + confirmation SnackBar displayed
      expect(find.text('منى عميلة'), findsNothing);
      expect(find.text('مطبخ سلوى'), findsOneWidget);
      expect(
          find.text('تم حذف الحساب وتنظيف بياناته بنجاح ✓'), findsOneWidget);
    });

    testWidgets(
        'Customer can select a specific meal from a multi-item order and send its exact product/order/vendor details',
        (tester) async {
      final svc = _TestSupportService();
      final multiOrder = OrderModel(
        id: 'ORD-MULTI-900',
        orderNumber: 'SK-900',
        customerId: 'cust-1',
        vendorId: 'vendor-1',
        vendorName: 'مطبخ أم أحمد',
        subtotal: 320,
        deliveryFee: 20,
        totalAmount: 340,
        status: 'delivered',
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        items: const [
          {
            'product_id': 'meal-1',
            'product_name': 'فرخة مشوية',
            'quantity': 1,
            'unit_price': 180,
          },
          {
            'product_id': 'meal-2',
            'product_name': 'طاجن بامية باللحمة',
            'quantity': 1,
            'unit_price': 140,
          },
        ],
        createdAt: DateTime(2026, 12, 2, 13, 0),
      );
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
          const SupportScreen(initialOrderId: 'ORD-MULTI-900'),
          overrides: [
            currentProfileProvider.overrideWith((ref) => custProfile),
            supportServiceProvider.overrideWithValue(svc),
            customerOrdersProvider
                .overrideWith((ref) => Stream.value([multiOrder])),
            orderDetailProvider('ORD-MULTI-900')
                .overrideWith((ref) => Stream.value(multiOrder)),
            mySupportTicketsProvider
                .overrideWith((ref) => Stream.value(const [])),
            mySupportOutboxProvider.overrideWith((ref) => const []),
            firebaseOnlineProvider.overrideWith((ref) => Stream.value(true)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Multi-item chips appear so customer can pick the specific meal with the issue
      final mealChip = find.widgetWithText(FilterChip, 'طاجن بامية باللحمة');
      await tester.ensureVisible(mealChip);
      await tester.pumpAndSettle();
      await tester.tap(mealChip);
      await tester.pumpAndSettle();

      final subjectField = find.widgetWithText(TextField, 'الموضوع *');
      final msgField = find.widgetWithText(TextField, 'نص الرسالة *');
      await tester.ensureVisible(subjectField);
      await tester.enterText(subjectField, 'مشكلة في الطاجن');
      await tester.ensureVisible(msgField);
      await tester.enterText(msgField, 'طاجن البامية وصل ناقص');
      await tester.pumpAndSettle();

      final sendBtn = find.text('إرسال الرسالة');
      await tester.ensureVisible(sendBtn);
      await tester.pumpAndSettle();
      await tester.tap(sendBtn);
      await tester.pumpAndSettle();

      expect(svc.lastCreatedTicketPayload, isNotNull);
      expect(svc.lastCreatedTicketPayload!['orderId'], 'ORD-MULTI-900');
      expect(svc.lastCreatedTicketPayload!['orderNumber'], 'SK-900');
      expect(svc.lastCreatedTicketPayload!['productId'], 'meal-2');
      expect(
        svc.lastCreatedTicketPayload!['productName'],
        'طاجن بامية باللحمة',
      );
      expect(svc.lastCreatedTicketPayload!['vendorId'], 'vendor-1');
      expect(svc.lastCreatedTicketPayload!['vendorName'], 'مطبخ أم أحمد');
    });
  });
}
