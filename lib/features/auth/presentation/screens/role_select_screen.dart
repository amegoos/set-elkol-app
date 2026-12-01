import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../providers/auth_provider.dart';

class RoleSelectScreen extends ConsumerStatefulWidget {
  const RoleSelectScreen({super.key});

  @override
  ConsumerState<RoleSelectScreen> createState() => _RoleSelectScreenState();
}

class _RoleSelectScreenState extends ConsumerState<RoleSelectScreen> {
  UserRole? _selected;
  bool _isLoading = false;

  Future<void> _confirm() async {
    if (_selected == null) return;
    setState(() => _isLoading = true);

    try {
      final error =
          await ref.read(authProvider.notifier).setRole(_selected!);
      if (!mounted) return;
      if (error != null) {
        context.showSnack(error, isError: true);
      } else {
        if (_selected == UserRole.vendor) {
          context.go(RouteNames.vendorSetup);
        } else {
          context.go(RouteNames.customerHome);
        }
      }
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('حدث خطأ أثناء حفظ الدور المحدد', 'Failed to save role'),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldBg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48).clamp(0.0, double.infinity),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 16),
                      Text(
                        context.tr('مرحباً بك في ست الكل!', 'Welcome to Set El Kol!'),
                        style: AppTypography.headlineMedium
                            .copyWith(color: context.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('اختر دورك للبدء', 'Choose how you want to start'),
                        style: AppTypography.bodyLarge
                            .copyWith(color: context.textSecondary),
                      ),
                      const SizedBox(height: 28),
                      _RoleCard(
                        title: context.tr('أنا عميل', 'I am a Customer'),
                        subtitle: context.tr(
                          'أريد الطلب وتذوق أكل بيتي أصيل',
                          'I want to discover and order authentic homemade food',
                        ),
                        icon: Icons.shopping_basket_outlined,
                        isSelected: _selected == UserRole.customer,
                        onTap: () => setState(() => _selected = UserRole.customer),
                      ),
                      const SizedBox(height: 16),
                      _RoleCard(
                        title: context.tr('أنا طاهية / بائعة', 'I am a Home Chef'),
                        subtitle: context.tr(
                          'أريد البيع ومشاركة وصفاتي البيتية',
                          'I want to sell and share my homemade dishes',
                        ),
                        icon: Icons.storefront_outlined,
                        isSelected: _selected == UserRole.vendor,
                        onTap: () => setState(() => _selected = UserRole.vendor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  AppButton(
                    label: context.tr('تأكيد الاختيار', 'Confirm Role'),
                    onPressed: _selected != null ? _confirm : null,
                    isLoading: _isLoading,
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

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.1)
              : context.cardBg,
          borderRadius: AppRadius.card,
          border: Border.all(
            color: isSelected ? AppColors.primary : context.borderCol,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary.withValues(alpha: 0.16)
                    : context.surfaceSubtle,
                borderRadius: AppRadius.medium,
              ),
              child: Icon(
                icon,
                color: isSelected ? AppColors.primary : context.textSecondary,
                size: 28,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.titleMedium.copyWith(
                      color:
                          isSelected ? AppColors.primary : context.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: AppTypography.bodySmall.copyWith(
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(Icons.check_circle, color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}
