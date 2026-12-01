import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../constants/route_names.dart';
import '../domain/entities/address.dart';
import '../domain/entities/support_ticket.dart';
import '../domain/entities/user_profile.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/access_denied_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/auth_screen.dart';
import '../../features/auth/presentation/screens/role_select_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/phone_login_screen.dart';
import '../../features/auth/presentation/screens/phone_otp_screen.dart';
import '../../features/customer/presentation/screens/customer_shell.dart';
import '../../features/customer/presentation/screens/home_screen.dart';
import '../../features/customer/presentation/screens/search_screen.dart';
import '../../features/customer/presentation/screens/cart_screen.dart';
import '../../features/customer/presentation/screens/orders_screen.dart';
import '../../features/customer/presentation/screens/profile_screen.dart';
import '../../features/customer/presentation/screens/edit_profile_screen.dart';
import '../../features/customer/presentation/screens/vendor_detail_screen.dart';
import '../../features/customer/presentation/screens/product_detail_screen.dart';
import '../../features/customer/presentation/screens/checkout_screen.dart';
import '../../features/customer/presentation/screens/order_tracking_screen.dart';
import '../../features/customer/presentation/screens/favorites_screen.dart';
import '../../features/customer/presentation/screens/addresses_screen.dart';
import '../../features/customer/presentation/screens/add_edit_address_screen.dart';
import '../../features/customer/presentation/screens/rate_review_screen.dart';
import '../../features/customer/presentation/screens/support_screen.dart';
import '../../features/customer/presentation/screens/ticket_conversation_screen.dart';
import '../../features/customer/presentation/screens/legal_screen.dart';
import '../../features/vendor/presentation/screens/vendor_shell.dart';
import '../../features/vendor/presentation/screens/vendor_dashboard_screen.dart';
import '../../features/vendor/presentation/screens/vendor_products_screen.dart';
import '../../features/vendor/presentation/screens/vendor_orders_screen.dart';
import '../../features/vendor/presentation/screens/vendor_earnings_screen.dart';
import '../../features/vendor/presentation/screens/vendor_biz_profile_screen.dart';
import '../../features/vendor/presentation/screens/vendor_setup_screen.dart';
import '../../features/vendor/presentation/screens/add_edit_product_screen.dart';
import '../../features/notifications/presentation/screens/notifications_screen.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';

/// Bridges Riverpod AuthState changes to GoRouter's refreshListenable.
/// Only notifies when real authentication status, user ID, or user role changes.
/// Crucially ignores transient loading and in-form error transitions, which
/// previously caused screen reloads, disposing of active forms, losing inputs,
/// and dropping user feedback.
class RouterRefreshNotifier extends ChangeNotifier {
  RouterRefreshNotifier(this._ref) {
    _ref.listen<AuthState>(authProvider, (previous, next) {
      final statusChanged = previous?.status != next.status;
      final authStatusChanged =
          previous?.isAuthenticated != next.isAuthenticated;
      final userChanged = previous?.user?.uid != next?.user?.uid;
      final profileChanged = previous?.profile != next.profile;
      final roleChanged =
          next.isAuthenticated && previous?.profile?.role != next.profile?.role;

      if (statusChanged ||
          authStatusChanged ||
          userChanged ||
          profileChanged ||
          roleChanged) {
        debugPrint(
          '[Router] Refreshing routes: statusChanged=$statusChanged, '
          'authStatusChanged=$authStatusChanged, userChanged=$userChanged, '
          'profileChanged=$profileChanged, roleChanged=$roleChanged '
          '(isAuth=${next.isAuthenticated}, role=${next.profile?.role.name})',
        );
        notifyListeners();
      }
    });
  }

  final Ref _ref;
}

final routerRefreshNotifierProvider = Provider<RouterRefreshNotifier>((ref) {
  return RouterRefreshNotifier(ref);
});

/// Pure route decision helper used by GoRouter and unit-tested directly.
String? evaluateAuthRedirect({
  required AuthState authState,
  required String matchedLocation,
  required Uri uri,
}) {
  final uriString = uri.toString();
  if (uriString.contains('firebaseauth') ||
      uriString.contains('googleusercontent') ||
      uriString.startsWith('com.googleusercontent.apps')) {
    return RouteNames.splash;
  }

  final isOnSplash = matchedLocation == RouteNames.splash;
  final isOnAuth = matchedLocation == RouteNames.login ||
      matchedLocation == RouteNames.register;
  final isOnPhoneLogin = matchedLocation == RouteNames.phoneLogin;
  final isOnPhoneOtp = matchedLocation == RouteNames.phoneOtp;
  final isOnRoleSelect = matchedLocation == RouteNames.roleSelect;
  final isOnForgot = matchedLocation == RouteNames.forgotPassword;
  final isOnVendorSetup = matchedLocation == RouteNames.vendorSetup;
  final isOnLoginCallback = matchedLocation == RouteNames.loginCallback;
  final isOnResolvingRole = matchedLocation == RouteNames.resolvingRole;
  final isOnAccessDenied = matchedLocation == RouteNames.accessDenied;

  // Fail-closed safe role-resolution gate: prevents routing before role/Admin check completes
  if (authState.status == AuthStatus.resolvingRole) {
    return isOnResolvingRole ? null : RouteNames.resolvingRole;
  }

  // Explicit Access Denied gate (e.g. official admin account missing server Admin claim)
  if (authState.status == AuthStatus.accessDenied) {
    return isOnAccessDenied ? null : RouteNames.accessDenied;
  }

  // Do not interrupt while initial session check or login submission is in flight
  if (authState.status == AuthStatus.initial) return null;
  if (authState.status == AuthStatus.loading) return null;

  final isAuth = authState.isAuthenticated;
  final profile = authState.profile;

  if (!isAuth) {
    if (isOnSplash ||
        isOnAuth ||
        isOnForgot ||
        isOnPhoneLogin ||
        isOnPhoneOtp ||
        isOnLoginCallback) {
      return null;
    }
    return RouteNames.login;
  }

  if (profile == null) {
    if (isOnRoleSelect) return null;
    return RouteNames.roleSelect;
  }

  // Official admin email must never route to Customer Home or Vendor Dashboard without admin role
  final isOfficialEmail =
      (profile.email ?? '').trim().toLowerCase() == AuthNotifier.officialAdminEmail;
  if (isOfficialEmail && !profile.isAdmin) {
    return isOnAccessDenied ? null : RouteNames.accessDenied;
  }

  if (isOnSplash ||
      isOnAuth ||
      isOnRoleSelect ||
      isOnPhoneLogin ||
      isOnPhoneOtp ||
      isOnLoginCallback ||
      isOnResolvingRole ||
      (isOnAccessDenied && profile.isAdmin)) {
    if (profile.isAdmin) return RouteNames.adminDashboard;
    return profile.isVendor
        ? RouteNames.vendorDashboard
        : RouteNames.customerHome;
  }

  // Strict Admin RBAC guard — unauthorized users see Access Denied screen
  if (matchedLocation.startsWith('/admin') && !profile.isAdmin) {
    return isOnAccessDenied ? null : RouteNames.accessDenied;
  }

  // Admin account must stay in Admin Dashboard (never lands on Customer Home or Vendor Dashboard)
  if (profile.isAdmin &&
      !matchedLocation.startsWith('/admin') &&
      !matchedLocation.startsWith('/support/ticket')) {
    return RouteNames.adminDashboard;
  }

  if (matchedLocation.startsWith(RouteNames.vendorDashboard) &&
      !profile.isVendor &&
      !profile.isAdmin) {
    return RouteNames.vendorSetup;
  }

  if (isOnVendorSetup) return null;

  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ref.watch(routerRefreshNotifierProvider);

  return GoRouter(
    initialLocation: RouteNames.splash,
    refreshListenable: refreshNotifier,
    debugLogDiagnostics: true,
    errorBuilder: (context, state) {
      debugPrint('[Router] Recovering gracefully from unhandled location or OAuth callback: ${state.uri}');
      return const SplashScreen();
    },
    redirect: (context, state) => evaluateAuthRedirect(
      authState: ref.read(authProvider),
      matchedLocation: state.matchedLocation,
      uri: state.uri,
    ),
    routes: [
      GoRoute(
        path: RouteNames.splash,
        builder: (_, __) => const SplashScreen(),
      ),
      GoRoute(
        path: RouteNames.resolvingRole,
        builder: (_, __) => const RoleResolvingScreen(),
      ),
      GoRoute(
        path: RouteNames.accessDenied,
        builder: (_, __) => const AccessDeniedScreen(),
      ),
      GoRoute(
        path: RouteNames.login,
        builder: (_, __) => const AuthScreen(),
      ),
      GoRoute(
        path: RouteNames.phoneLogin,
        builder: (_, __) => const PhoneLoginScreen(),
      ),
      GoRoute(
        path: RouteNames.phoneOtp,
        builder: (_, state) {
          final phone = state.extra as String? ?? '';
          return PhoneOtpScreen(phone: phone);
        },
      ),
      GoRoute(
        path: RouteNames.loginCallback,
        builder: (_, __) => const Scaffold(
          body: Center(
            child: CircularProgressIndicator(),
          ),
        ),
      ),
      GoRoute(
        path: RouteNames.forgotPassword,
        builder: (_, __) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: RouteNames.roleSelect,
        builder: (_, __) => const RoleSelectScreen(),
      ),
      GoRoute(
        path: RouteNames.vendorSetup,
        builder: (_, __) => const VendorSetupScreen(),
      ),

      // â”€â”€ Customer Shell â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => CustomerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.customerHome,
              builder: (_, __) => const HomeScreen(),
              routes: [
                GoRoute(
                  path: 'vendor/:vendorId',
                  builder: (_, state) => VendorDetailScreen(
                    vendorId: state.pathParameters['vendorId']!,
                  ),
                  routes: [
                    GoRoute(
                      path: 'product/:productId',
                      builder: (_, state) => ProductDetailScreen(
                        productId: state.pathParameters['productId']!,
                        vendorId: state.pathParameters['vendorId']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.search,
              builder: (_, __) => const SearchScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.cart,
              builder: (_, __) => const CartScreen(),
              routes: [
                GoRoute(
                  path: 'checkout',
                  builder: (_, __) => const CheckoutScreen(),
                ),
                GoRoute(
                  path: 'order-confirm/:orderId',
                  builder: (_, state) => OrderTrackingScreen(
                    orderId: state.pathParameters['orderId']!,
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.customerOrders,
              builder: (_, __) => const OrdersScreen(),
              routes: [
                GoRoute(
                  path: ':orderId',
                  builder: (_, state) => OrderTrackingScreen(
                    orderId: state.pathParameters['orderId']!,
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.customerProfile,
              builder: (_, __) => const ProfileScreen(),
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (_, __) => const EditProfileScreen(),
                ),
                GoRoute(
                  path: 'favorites',
                  builder: (_, __) => const FavoritesScreen(),
                ),
                GoRoute(
                  path: 'addresses',
                  builder: (_, __) => const AddressesScreen(),
                  routes: [
                    GoRoute(
                      path: 'add',
                      builder: (_, state) => AddEditAddressScreen(
                        existingAddress: state.extra as Address?,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ]),
        ],
      ),

      // â”€â”€ Vendor Shell â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => VendorShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.vendorDashboard,
              builder: (_, __) => const VendorDashboardScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.vendorProducts,
              builder: (_, __) => const VendorProductsScreen(),
              routes: [
                GoRoute(
                  path: 'add',
                  builder: (_, __) => const AddEditProductScreen(),
                ),
                GoRoute(
                  path: ':productId/edit',
                  builder: (_, state) => AddEditProductScreen(
                    productId: state.pathParameters['productId'],
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.vendorOrders,
              builder: (_, __) => const VendorOrdersScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.vendorEarnings,
              builder: (_, __) => const VendorEarningsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RouteNames.vendorBizProfile,
              builder: (_, __) => const VendorBizProfileScreen(),
            ),
          ]),
        ],
      ),

      GoRoute(
        path: RouteNames.vendorProfile,
        builder: (_, state) => VendorDetailScreen(
          vendorId: state.pathParameters['vendorId']!,
        ),
      ),
      GoRoute(
        path: RouteNames.productDetail,
        builder: (_, state) => ProductDetailScreen(
          productId: state.pathParameters['productId']!,
          vendorId: state.pathParameters['vendorId']!,
        ),
      ),
      GoRoute(
        path: RouteNames.rateReview,
        builder: (_, state) => RateReviewScreen(
          orderId: state.pathParameters['orderId']!,
        ),
      ),
      GoRoute(
        path: RouteNames.orderTracking,
        builder: (_, state) => OrderTrackingScreen(
          orderId: state.pathParameters['orderId']!,
        ),
      ),
      GoRoute(
        path: RouteNames.notifications,
        builder: (_, __) => const NotificationsScreen(),
      ),
      GoRoute(
        path: RouteNames.support,
        builder: (_, state) {
          final orderId = state.uri.queryParameters['orderId'];
          final catRaw = state.uri.queryParameters['category'];
          return SupportScreen(
            initialOrderId: orderId,
            initialCategory:
                catRaw != null ? SupportCategory.fromString(catRaw) : null,
          );
        },
      ),
      GoRoute(
        path: RouteNames.supportTicket,
        builder: (_, state) => TicketConversationScreen(
          ticketId: state.pathParameters['ticketId']!,
          isAdminView: state.uri.queryParameters['admin'] == '1',
        ),
      ),
      GoRoute(
        path: RouteNames.legal,
        builder: (_, __) => const LegalScreen(),
      ),
      GoRoute(
        path: RouteNames.adminDashboard,
        builder: (_, __) => const AdminDashboardScreen(),
      ),
    ],
  );
});
