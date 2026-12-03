import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/domain/entities/support_ticket.dart';
import '../providers/customer_providers.dart';

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(customerOrdersProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(title: Text(context.tr('طلباتي', 'My Orders'))),
      body: ordersAsync.when(
        data: (orders) {
          if (orders.isEmpty) {
            return AppEmptyWidget(
              message: context.tr(
                'لا توجد طلبات حتى الآن\nابدئي باستكشاف مطابخ ست الكل',
                'No orders yet\nStart exploring authentic home kitchens',
              ),
              icon: Icons.receipt_long_outlined,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: orders.length,
            itemBuilder: (_, i) => _OrderCard(order: orders[i]),
          );
        },
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الطلبات', 'Could not load orders'),
          onRetry: () => ref.invalidate(customerOrdersProvider),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});
  final OrderModel order;

  Color get _statusColor {
    switch (order.status) {
      case 'pending':
        return AppColors.pendingStatus;
      case 'accepted':
        return AppColors.acceptedStatus;
      case 'preparing':
        return AppColors.preparingStatus;
      case 'ready':
      case 'out_for_delivery':
        return AppColors.readyStatus;
      case 'completed':
      case 'delivered':
        return AppColors.completedStatus;
      case 'cancelled':
      case 'rejected':
        return AppColors.cancelledStatus;
      default:
        return AppColors.textSecondary;
    }
  }

  String _statusLabel(BuildContext context) {
    switch (order.status) {
      case 'pending':
        return context.tr('في الانتظار', 'Pending');
      case 'accepted':
        return context.tr('مقبول', 'Accepted');
      case 'preparing':
        return context.tr('قيد التحضير', 'Preparing');
      case 'ready':
        return context.tr('جاهز', 'Ready');
      case 'out_for_delivery':
        return context.tr('في الطريق', 'Out for Delivery');
      case 'completed':
      case 'delivered':
        return context.tr('مكتمل', 'Completed');
      case 'cancelled':
        return context.tr('ملغي', 'Cancelled');
      case 'rejected':
        return context.tr('مرفوض', 'Rejected');
      default:
        return order.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemCount = order.items.fold<int>(
      0,
      (sum, it) => sum + ((it['quantity'] as num?)?.toInt() ?? 1),
    );

    return GestureDetector(
      onTap: () => context.push('/my-orders/${order.id}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: AppRadius.card,
          border: Border.all(color: context.borderCol),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    order.orderNumber != null
                        ? '#${order.orderNumber} • ${order.vendorName ?? context.tr('مطبخ ست الكل', 'Set El Kol Kitchen')}'
                        : (order.vendorName ??
                            context.tr('مطبخ ست الكل', 'Set El Kol Kitchen')),
                    style: AppTypography.titleSmall
                        .copyWith(color: context.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor.withValues(alpha: 0.14),
                    borderRadius: AppRadius.chip,
                  ),
                  child: Text(
                    _statusLabel(context),
                    style: AppTypography.labelSmall.copyWith(
                      color: _statusColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final itemsLabel = SupportTicket.formatOrderItemsLabel(order);
                if (itemsLabel != null && itemsLabel.isNotEmpty) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      itemsLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textSecondary),
                    ),
                  );
                }
                if (itemCount > 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      context.tr('$itemCount وجبة', '$itemCount item(s)'),
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textSecondary),
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${order.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                  style: AppTypography.priceTag,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () {
                          final uri = Uri(
                            path: RouteNames.support,
                            queryParameters: {
                              'orderId': order.id,
                              'category': 'order_issue',
                            },
                          ).toString();
                          context.push(uri);
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.support_agent_outlined,
                            size: 14),
                        label: Text(
                          context.tr('شكوى / دعم', 'Report Issue'),
                          style: AppTypography.labelSmall.copyWith(
                            color: context.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        context.tr('التفاصيل والتتبع ›', 'Track Details ›'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
