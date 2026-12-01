import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/services/support_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../notifications/presentation/screens/notifications_screen.dart';
import '../providers/vendor_providers.dart';

class VendorDashboardScreen extends ConsumerWidget {
  const VendorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final earnings = ref.watch(vendorEarningsProvider);
    final orders = ref.watch(vendorOrdersListProvider);
    final supportUnread = ref.watch(mySupportUnreadCountProvider);
    final notifUnread = ref.watch(unreadNotificationsCountProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('لوحة التحكم — ست الكل'),
        actions: [
          IconButton(
            tooltip: 'التبديل إلى وضع العميل',
            icon: const Icon(Icons.shopping_bag_outlined,
                color: AppColors.primary),
            onPressed: () async {
              await ref.read(authProvider.notifier).switchRole();
              if (context.mounted) {
                context.go(RouteNames.customerHome);
              }
            },
          ),
          IconButton(
            tooltip: 'الدعم الفني والتذاكر',
            icon: Badge.count(
              count: supportUnread,
              isLabelVisible: supportUnread > 0,
              backgroundColor: AppColors.primary,
              child: const Icon(Icons.support_agent_outlined),
            ),
            onPressed: () => context.push(RouteNames.support),
          ),
          IconButton(
            icon: Badge.count(
              count: notifUnread,
              isLabelVisible: notifUnread > 0,
              backgroundColor: AppColors.primary,
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: () => context.push(RouteNames.notifications),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout, color: AppColors.error),
            onPressed: () => _confirmLogout(context, ref),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Greeting
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.accent, AppColors.accentDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: AppRadius.card,
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: Colors.white.withOpacity(0.2),
                    child: Text(
                      profile?.name.isNotEmpty == true ? profile!.name[0] : 'V',
                      style: AppTypography.titleLarge
                          .copyWith(color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'أهلاً، ${profile?.name.split(' ').first ?? 'بائع'}',
                        style: AppTypography.titleMedium
                            .copyWith(color: Colors.white),
                      ),
                      Text(
                        'متجرك شغال! 🌟',
                        style: AppTypography.bodySmall.copyWith(
                          color: Colors.white.withOpacity(0.85),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Earnings cards
            Text('الأرباح', style: AppTypography.titleLarge),
            const SizedBox(height: 12),
            earnings.when(
              data: (e) => Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: _StatCard(
                              label: 'اليوم',
                              value: '${e.todayTotal.toStringAsFixed(0)} ج.م',
                              icon: Icons.today,
                              color: AppColors.primary)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: _StatCard(
                              label: 'الأسبوع',
                              value: '${e.weekTotal.toStringAsFixed(0)} ج.م',
                              icon: Icons.date_range,
                              color: AppColors.accent)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                          child: _StatCard(
                              label: 'الشهر',
                              value: '${e.monthTotal.toStringAsFixed(0)} ج.م',
                              icon: Icons.calendar_month,
                              color: AppColors.warning)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: _StatCard(
                              label: 'إجمالي الطلبات',
                              value: '${e.totalOrders}',
                              icon: Icons.shopping_bag_outlined,
                              color: AppColors.acceptedStatus,
                              onTap: () => context.go(RouteNames.vendorOrders))),
                    ],
                  ),
                ],
              ),
              loading: () => const AppLoadingSpinner(),
              error: (e, _) =>
                  const AppErrorWidget(message: 'تعذر تحميل الأرباح'),
            ),

            const SizedBox(height: 24),
            Text('آخر الطلبات', style: AppTypography.titleLarge),
            const SizedBox(height: 12),

            orders.when(
              data: (os) {
                final recent = os.take(5).toList();
                if (recent.isEmpty) {
                  return const AppEmptyWidget(
                    message: 'لا توجد طلبات بعد',
                    icon: Icons.receipt_long_outlined,
                  );
                }
                return Column(
                  children:
                      recent.map((o) => _OrderSummaryTile(order: o)).toList(),
                );
              },
              loading: () => const AppLoadingSpinner(),
              error: (e, _) =>
                  const AppErrorWidget(message: 'تعذر تحميل الطلبات'),
            ),

            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة منتج'),
                    onPressed: () =>
                        context.push('${RouteNames.vendorProducts}/add'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.receipt_long),
                    label: const Text('كل الطلبات'),
                    onPressed: () => context.go(RouteNames.vendorOrders),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'تسجيل الخروج',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : AppColors.textPrimary,
            fontSize: 18,
          ),
        ),
        content: Text(
          'هل تريد تأكيد تسجيل الخروج والعودة للشاشة الرئيسية؟',
          style: TextStyle(
            color: isDark ? Colors.white70 : AppColors.textSecondary,
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(
              'إلغاء',
              style: TextStyle(color: isDark ? Colors.white70 : AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              await ref.read(authProvider.notifier).signOut();
              if (context.mounted) {
                context.go(RouteNames.login);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });
  final String label, value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final content = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        borderRadius: AppRadius.card,
        border: Border.all(color: isDark ? Colors.white12 : AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(value, style: AppTypography.titleLarge.copyWith(color: color, fontWeight: FontWeight.bold)),
          Text(
            label,
            style: AppTypography.bodySmall.copyWith(
              color: isDark ? Colors.white70 : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: content,
      );
    }
    return content;
  }
}

class _OrderSummaryTile extends StatelessWidget {
  const _OrderSummaryTile({required this.order});
  final VendorOrder order;

  Color get _statusColor {
    switch (order.status) {
      case 'pending':
        return AppColors.pendingStatus;
      case 'accepted':
        return AppColors.acceptedStatus;
      case 'preparing':
        return AppColors.preparingStatus;
      case 'ready':
        return AppColors.readyStatus;
      case 'delivered':
        return AppColors.completedStatus;
      case 'cancelled':
        return AppColors.cancelledStatus;
      default:
        return AppColors.textSecondary;
    }
  }

  String get _statusLabel {
    switch (order.status) {
      case 'pending':
        return 'في الانتظار';
      case 'accepted':
        return 'مقبول';
      case 'preparing':
        return 'قيد التحضير';
      case 'ready':
        return 'جاهز';
      case 'delivered':
        return 'تم التسليم';
      case 'cancelled':
        return 'ملغي';
      default:
        return order.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: () => context.go(RouteNames.vendorOrders),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
          borderRadius: AppRadius.card,
          border: Border.all(color: isDark ? Colors.white12 : AppColors.cardBorder),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.customerName ?? 'عميل',
                    style: AppTypography.titleSmall.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${order.totalAmount.toStringAsFixed(0)} ج.م',
                    style: AppTypography.bodySmall.copyWith(
                      color: isDark ? AppColors.primaryLight : AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _statusColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _statusLabel,
                style: AppTypography.labelSmall.copyWith(
                  color: _statusColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
