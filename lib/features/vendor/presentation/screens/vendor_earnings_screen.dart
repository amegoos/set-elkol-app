import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../providers/vendor_providers.dart';

class VendorEarningsScreen extends ConsumerWidget {
  const VendorEarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earningsAsync = ref.watch(vendorEarningsProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('الأرباح والتقارير المالية', 'Earnings & Payouts')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(vendorEarningsProvider),
          ),
        ],
      ),
      body: earningsAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الأرباح', 'Failed to load earnings'),
          onRetry: () => ref.invalidate(vendorEarningsProvider),
        ),
        data: (earnings) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Net Revenue Hero Card
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.accentDark, AppColors.accent],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: AppRadius.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'صافي الأرباح (بعد خصم عمولة المنصة ${earnings.commissionRatePercent.toStringAsFixed(0)}%)',
                        'Net Revenue (after ${earnings.commissionRatePercent.toStringAsFixed(0)}% platform fee)',
                      ),
                      style: AppTypography.bodyMedium
                          .copyWith(color: Colors.white70),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${earnings.netTotal.toStringAsFixed(2)} ${context.tr('ج.م', 'EGP')}',
                      style: AppTypography.headlineLarge.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            context.tr(
                              'إجمالي المبيعات: ${earnings.grossTotal.toStringAsFixed(0)} ج.م',
                              'Gross: ${earnings.grossTotal.toStringAsFixed(0)} EGP',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall
                                .copyWith(color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            context.tr(
                              'العمولة: ${earnings.commissionAmount.toStringAsFixed(0)} ج.م',
                              'Fee: ${earnings.commissionAmount.toStringAsFixed(0)} EGP',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall
                                .copyWith(color: Colors.white70),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              _EarningStatCard(
                icon: Icons.today_outlined,
                label: context.tr('مبيعات اليوم', 'Today Sales'),
                value:
                    '${earnings.todayTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                color: AppColors.primary,
              ),
              const SizedBox(height: 10),
              _EarningStatCard(
                icon: Icons.date_range_outlined,
                label: context.tr('مبيعات آخر 7 أيام', 'Last 7 Days'),
                value:
                    '${earnings.weekTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                color: AppColors.accent,
              ),
              const SizedBox(height: 10),
              _EarningStatCard(
                icon: Icons.calendar_month_outlined,
                label: context.tr('مبيعات الشهر الحالي', 'This Month'),
                value:
                    '${earnings.monthTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                color: AppColors.deliveryBadge,
              ),
              const SizedBox(height: 10),
              _EarningStatCard(
                icon: Icons.receipt_long_outlined,
                label: context.tr('الطلبات المحتسبة (غير الملغاة)', 'Counted Orders'),
                value: '${earnings.totalOrders}',
                color: AppColors.pendingStatus,
              ),

              if (earnings.totalOrders == 0) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: context.borderCol),
                  ),
                  child: Text(
                    context.tr(
                      'لا توجد مبيعات مسجلة لمطبخك حتى الآن. ستظهر أرباحك الحقيقية تلقائياً بمجرد استقبال الطلبات.',
                      'No real orders recorded yet. Net earnings will update live as orders arrive.',
                    ),
                    style: AppTypography.bodySmall
                        .copyWith(color: context.textSecondary),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EarningStatCard extends StatelessWidget {
  const _EarningStatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: AppRadius.card,
        border: Border.all(color: context.borderCol),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: AppTypography.titleMedium.copyWith(color: color)),
                Text(label,
                    style: AppTypography.bodySmall
                        .copyWith(color: context.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
