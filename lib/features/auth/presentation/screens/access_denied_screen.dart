import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../providers/auth_provider.dart';

class AccessDeniedScreen extends ConsumerWidget {
  const AccessDeniedScreen({super.key, this.customMessage});

  final String? customMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final profile = authState.profile;
    final email = authState.user?.email ?? profile?.email ?? '';
    final isOfficialEmail =
        email.trim().toLowerCase() == AuthNotifier.officialAdminEmail;
    final canGoHome = profile != null && !isOfficialEmail;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.card,
                border: Border.all(color: context.borderCol),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.gpp_bad_rounded,
                      color: AppColors.error,
                      size: 48,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    context.tr(
                      'غير مصرح بالوصول إلى لوحة الإدارة',
                      'Admin Access Denied',
                    ),
                    textAlign: TextAlign.center,
                    style: AppTypography.headlineSmall.copyWith(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    customMessage ??
                        authState.errorMessage ??
                        context.tr(
                          'هذا الحساب لا يملك تفويضاً موثقاً بصلاحية الإدارة (Firebase Custom Claims / Admins Allowlist). لا يمكن فتح لوحة التحكم دون اعتماد الصلاحية من الخادم.',
                          'This account does not have verified server-side Admin authorization (Custom Claims / Admins Allowlist). Access cannot be granted.',
                        ),
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium.copyWith(
                      color: context.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: context.surfaceSubtle,
                        borderRadius: AppRadius.chip,
                      ),
                      child: Text(
                        email,
                        style: AppTypography.labelSmall
                            .copyWith(color: context.textSecondary),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  AppButton(
                    label: context.tr(
                      'إعادة التحقق من الصلاحيات',
                      'Retry Authorization Check',
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    onPressed: () =>
                        ref.read(authProvider.notifier).retryRoleResolution(),
                  ),
                  if (canGoHome) ...[
                    const SizedBox(height: 10),
                    AppButton(
                      label: context.tr('العودة للصفحة الرئيسية', 'Go to Home'),
                      isOutlined: true,
                      onPressed: () {
                        context.go(
                          profile.isVendor
                              ? RouteNames.vendorDashboard
                              : RouteNames.customerHome,
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () async {
                      await ref.read(authProvider.notifier).signOut();
                      if (context.mounted) context.go(RouteNames.login);
                    },
                    icon: const Icon(Icons.logout_rounded,
                        color: AppColors.error, size: 18),
                    label: Text(
                      context.tr('تسجيل الخروج', 'Sign Out'),
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoleResolvingScreen extends StatelessWidget {
  const RoleResolvingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldBg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppColors.primary),
              const SizedBox(height: 18),
              Text(
                context.tr(
                  'جاري التحقق من الحساب والصلاحيات...',
                  'Verifying account role & permissions...',
                ),
                textAlign: TextAlign.center,
                style: AppTypography.titleSmall.copyWith(
                  color: context.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
