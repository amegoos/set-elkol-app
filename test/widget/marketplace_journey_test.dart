import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:set_elkol_app/core/domain/entities/user_profile.dart';
import 'package:set_elkol_app/core/localization/app_localizations.dart';
import 'package:set_elkol_app/core/theme/app_theme.dart';
import 'package:set_elkol_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/phone_login_screen.dart';
import 'package:set_elkol_app/features/auth/presentation/screens/role_select_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/providers/customer_providers.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/cart_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/favorites_screen.dart';
import 'package:set_elkol_app/features/customer/presentation/screens/orders_screen.dart';
import 'package:set_elkol_app/features/vendor/presentation/providers/vendor_providers.dart';
import 'package:set_elkol_app/features/vendor/presentation/screens/vendor_dashboard_screen.dart';

Widget _themedTestApp(Widget child, {ThemeMode mode = ThemeMode.dark}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: mode,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizationConfig.supportedLocales,
    localizationsDelegates: AppLocalizationConfig.delegates,
    home: child,
  );
}

void main() {
  testWidgets('PhoneLoginScreen has zero hardcoded test OTP bypass hints',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(child: _themedTestApp(const PhoneLoginScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('كود التأكيد الجاهز'), findsNothing);
    expect(find.text('123456'), findsNothing);
    expect(find.text('01000000000'), findsNothing);
    expect(find.text('إرسال رمز التحقق'), findsOneWidget);
  });

  testWidgets('RoleSelectScreen renders cleanly in Dark Mode', (tester) async {
    await tester.pumpWidget(
      ProviderScope(child: _themedTestApp(const RoleSelectScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('أنا عميل'), findsOneWidget);
    expect(find.text('أنا طاهية / بائعة'), findsOneWidget);
  });

  testWidgets('ForgotPasswordScreen renders cleanly in Dark Mode',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(child: _themedTestApp(const ForgotPasswordScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
  });

  testWidgets('VendorDashboardScreen does NOT expose an Admin privilege button',
      (tester) async {
    final vendorProfile = UserProfile(
      id: 'vendor-1',
      name: 'أم أحمد',
      role: UserRole.vendor,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentProfileProvider.overrideWith((ref) => vendorProfile),
          vendorOrdersListProvider.overrideWith((ref) => Stream.value(const [])),
          vendorEarningsProvider.overrideWith((ref) async => VendorEarnings()),
          myProductsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: _themedTestApp(const VendorDashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.admin_panel_settings_outlined), findsNothing);
    expect(find.byIcon(Icons.admin_panel_settings_rounded), findsNothing);
  });

  testWidgets('CartScreen empty state renders in Dark Mode', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith((ref) => CartNotifier()),
        ],
        child: _themedTestApp(const CartScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.shopping_cart_outlined), findsOneWidget);
  });

  testWidgets('FavoritesScreen empty state renders in Dark Mode',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favoritesProvider.overrideWithValue(const AsyncValue.data([])),
        ],
        child: _themedTestApp(const FavoritesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
  });

  testWidgets('OrdersScreen empty state renders in Dark Mode', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customerOrdersProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: _themedTestApp(const OrdersScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
  });
}
