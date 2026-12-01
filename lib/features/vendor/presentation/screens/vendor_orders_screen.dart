import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../providers/vendor_providers.dart';

class VendorOrdersScreen extends ConsumerWidget {
  const VendorOrdersScreen({super.key});

  Future<void> _updateOrderStatus(
    BuildContext context,
    WidgetRef ref,
    VendorOrder order,
    String newStatus, {
    String? note,
  }) async {
    try {
      bool updatedViaFn = false;
      try {
        final fn = ref.read(firebaseFunctionsProvider);
        await fn.httpsCallable('updateOrderStatus').call({
          'order_id': order.id,
          'status': newStatus,
          if (note != null && note.isNotEmpty) 'note': note,
        }).timeout(const Duration(seconds: 8));
        updatedViaFn = true;
      } on FirebaseFunctionsException catch (e) {
        if (e.code == 'permission-denied' ||
            e.code == 'failed-precondition' ||
            e.code == 'invalid-argument') {
          throw Exception(e.message ?? e.code);
        }
      } catch (_) {}

      if (!updatedViaFn) {
        final db = ref.read(firebaseDatabaseProvider);
        await db.ref('orders/${order.id}').update({
          'status': newStatus,
          'order_status': newStatus,
          if ((newStatus == 'cancelled' || newStatus == 'rejected') &&
              note != null &&
              note.isNotEmpty)
            'cancel_reason': note,
          'updated_at': DateTime.now().toIso8601String(),
        });
      }

      ref.invalidate(vendorOrdersListProvider);
      ref.invalidate(vendorEarningsProvider);
      if (context.mounted) {
        context.showSnack(context.tr(
          'تم تحديث حالة الطلب إلى ${_statusLabel(context, newStatus)} ✓',
          'Order moved to $newStatus ✓',
        ));
      }
    } catch (e) {
      if (context.mounted) {
        context.showSnack(
          context.tr('تعذر تحديث حالة الطلب: $e', 'Update failed: $e'),
          isError: true,
        );
      }
    }
  }

  Future<void> _promptCancelReason(
    BuildContext context,
    WidgetRef ref,
    VendorOrder order,
    String targetStatus,
  ) async {
    final ctrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardBg,
        title: Text(
          targetStatus == 'rejected'
              ? context.tr('سبب رفض الطلب', 'Reason for Rejection')
              : context.tr('سبب إلغاء الطلب', 'Reason for Cancellation'),
        ),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: context.tr(
              'مثال: المكونات غير متوفرة حالياً',
              'e.g. Out of ingredients',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.tr('رجوع', 'Back')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.tr('تأكيد', 'Confirm')),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      await _updateOrderStatus(
        context,
        ref,
        order,
        targetStatus,
        note: ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
      );
    }
    ctrl.dispose();
  }

  static String _statusLabel(BuildContext context, String status) {
    switch (status) {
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
      case 'rejected':
        return context.tr('مرفوض', 'Rejected');
      case 'cancelled':
        return context.tr('ملغي', 'Cancelled');
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(vendorOrdersListProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('طلبات المطبخ', 'Kitchen Orders')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(vendorOrdersListProvider),
            tooltip: context.tr('تحديث الطلبات', 'Refresh Orders'),
          ),
        ],
      ),
      body: ordersAsync.when(
        data: (orders) {
          if (orders.isEmpty) {
            return AppEmptyWidget(
              message: context.tr(
                'لا توجد طلبات واردة لمطبخك حتى الآن',
                'No kitchen orders received yet',
              ),
              icon: Icons.receipt_long_outlined,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: orders.length,
            itemBuilder: (_, i) {
              final o = orders[i];
              return _VendorOrderCard(
                order: o,
                statusLabel: _statusLabel(context, o.status),
                nextStatusLabel: (s) => _statusLabel(context, s),
                onStatusUpdate: (next) =>
                    _updateOrderStatus(context, ref, o, next),
                onCancelOrReject: (target) =>
                    _promptCancelReason(context, ref, o, target),
              );
            },
          );
        },
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الطلبات', 'Failed to load orders'),
          onRetry: () => ref.invalidate(vendorOrdersListProvider),
        ),
      ),
    );
  }
}

class _VendorOrderCard extends StatelessWidget {
  const _VendorOrderCard({
    required this.order,
    required this.statusLabel,
    required this.nextStatusLabel,
    required this.onStatusUpdate,
    required this.onCancelOrReject,
  });

  final VendorOrder order;
  final String statusLabel;
  final String Function(String) nextStatusLabel;
  final ValueChanged<String> onStatusUpdate;
  final ValueChanged<String> onCancelOrReject;

  static const _statusColors = {
    'pending': AppColors.pendingStatus,
    'accepted': AppColors.acceptedStatus,
    'preparing': AppColors.preparingStatus,
    'ready': AppColors.readyStatus,
    'out_for_delivery': AppColors.deliveryBadge,
    'completed': AppColors.completedStatus,
    'delivered': AppColors.completedStatus,
    'cancelled': AppColors.cancelledStatus,
    'rejected': AppColors.error,
  };

  /// Strict state machine aligned with Cloud Functions & RTDB Security Rules.
  String? get _nextStatus {
    switch (order.status) {
      case 'pending':
        return 'accepted';
      case 'accepted':
        return 'preparing';
      case 'preparing':
        return 'ready';
      case 'ready':
        return order.deliveryType == 'pickup'
            ? 'completed'
            : 'out_for_delivery';
      case 'out_for_delivery':
        return 'completed';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColors[order.status] ?? AppColors.textSecondary;
    final next = _nextStatus;
    final canCancel = order.status == 'pending' ||
        order.status == 'accepted' ||
        order.status == 'preparing';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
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
                      ? '#${order.orderNumber}'
                      : '#${order.id.length > 8 ? order.id.substring(0, 8).toUpperCase() : order.id.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    fontWeight: FontWeight.bold,
                    color: context.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: AppRadius.chip,
                ),
                child: Text(
                  statusLabel,
                  style: AppTypography.labelSmall.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (order.customerName != null)
            Text(
              '${context.tr('العميل:', 'Customer:')} ${order.customerName}',
              style: AppTypography.bodyMedium
                  .copyWith(color: context.textPrimary),
            ),
          if (order.deliveryAddress != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${context.tr('العنوان:', 'Address:')} ${order.deliveryAddress}',
                style: AppTypography.bodySmall
                    .copyWith(color: context.textSecondary),
              ),
            ),

          if (order.items.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(
                      'محتويات الطلب (${order.items.length}):',
                      'Order Items (${order.items.length}):',
                    ),
                    style: AppTypography.labelMedium
                        .copyWith(color: context.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  ...order.items.map((item) {
                    final itemName = item['product_name_snapshot'] ??
                        item['product_name'] ??
                        context.tr('وجبة بيتي', 'Homemade Meal');
                    final qty = (item['quantity'] as num?)?.toInt() ?? 1;
                    final price = item['total_price'] ??
                        item['subtotal'] ??
                        item['unit_price'] ??
                        0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '🍽️ $itemName × $qty',
                              style: AppTypography.bodySmall
                                  .copyWith(color: context.textPrimary),
                            ),
                          ),
                          Text(
                            '$price ${context.tr('ج.م', 'EGP')}',
                            style: AppTypography.labelMedium
                                .copyWith(color: AppColors.primary),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '${order.paymentMethod} • ${order.paymentStatus}',
                  style: AppTypography.bodySmall
                      .copyWith(color: context.textSecondary),
                ),
              ),
              Text(
                '${order.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                style: AppTypography.priceTag,
              ),
            ],
          ),

          if (order.paymentReference != null &&
              order.paymentReference!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '${context.tr('مرجع التحويل:', 'Ref:')} ${order.paymentReference}',
              style: AppTypography.labelSmall
                  .copyWith(color: AppColors.warning),
            ),
          ],

          if (next != null) ...[
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => onStatusUpdate(next),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                '→ ${nextStatusLabel(next)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
          if (canCancel) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => onCancelOrReject(
                order.status == 'pending' ? 'rejected' : 'cancelled',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error),
                minimumSize: const Size(double.infinity, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                order.status == 'pending'
                    ? context.tr('رفض الطلب', 'Reject Order')
                    : context.tr('إلغاء الطلب', 'Cancel Order'),
              ),
            ),
          ],
          const SizedBox(height: 8),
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
              minimumSize: const Size(double.infinity, 36),
            ),
            icon: const Icon(Icons.support_agent_outlined, size: 16),
            label: Text(
              context.tr(
                'إبلاغ الإدارة عن مشكلة في هذا الطلب',
                'Report Order Issue to Support',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
