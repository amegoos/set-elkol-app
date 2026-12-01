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
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_loading.dart';
import '../providers/customer_providers.dart';
import '../widgets/live_tracking_map_widget.dart';

class OrderTrackingScreen extends ConsumerStatefulWidget {
  const OrderTrackingScreen({super.key, required this.orderId});
  final String orderId;

  @override
  ConsumerState<OrderTrackingScreen> createState() =>
      _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen> {
  bool _isCancelling = false;

  Future<void> _cancelPendingOrder(OrderModel order) async {
    setState(() => _isCancelling = true);
    try {
      bool updatedViaFunction = false;
      try {
        final fn = ref.read(firebaseFunctionsProvider);
        await fn.httpsCallable('updateOrderStatus').call({
          'order_id': order.id,
          'status': 'cancelled',
          'note': 'Cancelled by customer',
        }).timeout(const Duration(seconds: 8));
        updatedViaFunction = true;
      } on FirebaseFunctionsException catch (e) {
        if (e.code == 'permission-denied' ||
            e.code == 'failed-precondition' ||
            e.code == 'invalid-argument') {
          throw Exception(e.message ?? e.code);
        }
      } catch (_) {}

      if (!updatedViaFunction) {
        await ref.read(firebaseDatabaseProvider).ref('orders/${order.id}').update({
          'status': 'cancelled',
          'order_status': 'cancelled',
          'cancel_reason': 'تم الإلغاء بناءً على طلب العميل',
          'updated_at': DateTime.now().toIso8601String(),
        });
      }

      if (!mounted) return;
      context.showSnack(
        context.tr('تم إلغاء الطلب بنجاح', 'Order cancelled'),
      );
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر إلغاء الطلب: $e', 'Could not cancel order: $e'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isCancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderDetailProvider(widget.orderId));

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('تتبع وتفاصيل الطلب', 'Order Tracking')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              context.pop();
            } else {
              context.go(RouteNames.customerHome);
            }
          },
        ),
      ),
      body: orderAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الطلب', 'Failed to load order'),
          onRetry: () => ref.invalidate(orderDetailProvider(widget.orderId)),
        ),
        data: (order) {
          if (order == null) {
            return AppEmptyWidget(
              message: context.tr('الطلب غير موجود', 'Order not found'),
              icon: Icons.receipt_long_outlined,
            );
          }

          final vendorAsync = order.vendorId != null
              ? ref.watch(vendorDetailProvider(order.vendorId!))
              : const AsyncValue.data(null);
          final vendor = vendorAsync.asData?.value;

          final isCancelled =
              order.status == 'cancelled' || order.status == 'rejected';
          final isCompleted =
              order.status == 'completed' || order.status == 'delivered';

          final steps = _timelineSteps(context, order.deliveryType == 'pickup');
          final currentStepIdx = _resolveStepIdx(order.status, steps);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Status summary header card
                Container(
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
                          Text(
                            order.orderNumber != null
                                ? '#${order.orderNumber}'
                                : '#${order.id.substring(0, order.id.length > 8 ? 8 : order.id.length)}',
                            style: AppTypography.titleMedium
                                .copyWith(color: context.textPrimary),
                          ),
                          _PaymentBadge(paymentStatus: order.paymentStatus),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        vendor?.name ??
                            order.vendorName ??
                            context.tr('مطبخ ست الكل', 'Set El Kol Kitchen'),
                        style: AppTypography.bodyMedium
                            .copyWith(color: context.textSecondary),
                      ),
                      if (order.deliveryAddress != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined,
                                size: 15, color: AppColors.primary),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                order.deliveryAddress!,
                                style: AppTypography.bodySmall
                                    .copyWith(color: context.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Real Interactive OpenStreetMap Route & Coordinates
                if (order.deliveryType != 'pickup') ...[
                  LiveTrackingMapWidget(
                    orderStatus: order.status,
                    vendorLat: vendor?.latitude,
                    vendorLng: vendor?.longitude,
                    vendorName: vendor?.name ?? order.vendorName,
                    customerLat: order.deliveryLat,
                    customerLng: order.deliveryLng,
                    deliveryAddress: order.deliveryAddress,
                    driverLat: order.driverLat,
                    driverLng: order.driverLng,
                  ),
                  const SizedBox(height: 16),
                ],

                // Status timeline or cancelled banner
                if (isCancelled)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: AppRadius.card,
                      border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.cancel_outlined,
                                color: AppColors.error),
                            const SizedBox(width: 8),
                            Text(
                              order.status == 'rejected'
                                  ? context.tr(
                                      'تم رفض الطلب من المطبخ',
                                      'Order rejected by kitchen',
                                    )
                                  : context.tr('تم إلغاء الطلب', 'Order cancelled'),
                              style: AppTypography.titleSmall
                                  .copyWith(color: AppColors.error),
                            ),
                          ],
                        ),
                        if (order.cancelReason != null &&
                            order.cancelReason!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            order.cancelReason!,
                            style: AppTypography.bodySmall
                                .copyWith(color: context.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('حالة الطلب', 'Order Progress'),
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                        const SizedBox(height: 12),
                        ...List.generate(steps.length, (idx) {
                          final step = steps[idx];
                          final done = idx <= currentStepIdx;
                          final active = idx == currentStepIdx;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                Icon(
                                  done
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked,
                                  color: done
                                      ? AppColors.primary
                                      : context.textMuted,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  step.label,
                                  style: AppTypography.bodyMedium.copyWith(
                                    color: active
                                        ? AppColors.primary
                                        : (done
                                            ? context.textPrimary
                                            : context.textMuted),
                                    fontWeight: active
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                const SizedBox(height: 16),

                // Historical Item Snapshot & Financial Totals
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: context.borderCol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('الأصناف والملخص المالي', 'Items & Totals'),
                        style: AppTypography.titleSmall
                            .copyWith(color: context.textPrimary),
                      ),
                      const SizedBox(height: 10),
                      ...order.items.map((item) {
                        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
                        final name = (item['product_name'] ??
                                item['name'] ??
                                context.tr('وجبة', 'Meal'))
                            .toString();
                        final lineTotal =
                            (item['total_price'] as num?)?.toDouble() ??
                                (((item['unit_price'] as num?)?.toDouble() ??
                                        0) *
                                    qty);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${qty}x $name',
                                  style: AppTypography.bodyMedium
                                      .copyWith(color: context.textPrimary),
                                ),
                              ),
                              Text(
                                '${lineTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                                style: AppTypography.bodyMedium
                                    .copyWith(color: context.textSecondary),
                              ),
                            ],
                          ),
                        );
                      }),
                      const Divider(height: 20),
                      _TotalLine(
                        label: context.tr('المجموع الفرعي', 'Subtotal'),
                        value:
                            '${order.subtotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                      ),
                      _TotalLine(
                        label: context.tr('التوصيل', 'Delivery'),
                        value:
                            '${order.deliveryFee.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                      ),
                      if (order.discountAmount > 0)
                        _TotalLine(
                          label: context.tr('الخصم', 'Discount'),
                          value:
                              '-${order.discountAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                          color: AppColors.success,
                        ),
                      const SizedBox(height: 6),
                      _TotalLine(
                        label: context.tr('الإجمالي', 'Total'),
                        value:
                            '${order.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                        isBold: true,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                if (order.status == 'pending')
                  OutlinedButton.icon(
                    onPressed:
                        _isCancelling ? null : () => _cancelPendingOrder(order),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    icon: const Icon(Icons.close_rounded),
                    label: Text(_isCancelling
                        ? context.tr('جاري الإلغاء...', 'Cancelling...')
                        : context.tr('إلغاء الطلب', 'Cancel Order')),
                  ),

                if (isCompleted) ...[
                  AppButton(
                    label: context.tr('تقييم الوجبات والمطبخ ⭐', 'Rate This Order ⭐'),
                    onPressed: () => context.push('/rate/${order.id}'),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton.icon(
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
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: BorderSide(
                        color: AppColors.primary.withValues(alpha: 0.45)),
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.support_agent_outlined, size: 18),
                  label: Text(
                    context.tr(
                      'الإبلاغ عن مشكلة أو شكوى لهذا الطلب',
                      'Report an Issue with This Order',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  List<_StatusStep> _timelineSteps(BuildContext context, bool isPickup) {
    return [
      _StatusStep('pending', context.tr('تم استلام الطلب', 'Order Received')),
      _StatusStep('accepted', context.tr('قبول المطبخ', 'Accepted')),
      _StatusStep('preparing', context.tr('جاري الطهي والتجهيز', 'Preparing')),
      _StatusStep('ready', context.tr('الأكل جاهز', 'Ready')),
      if (!isPickup)
        _StatusStep(
            'out_for_delivery', context.tr('في الطريق إليك', 'Out for Delivery')),
      _StatusStep('completed', context.tr('تم التسليم بنجاح', 'Completed')),
    ];
  }

  int _resolveStepIdx(String status, List<_StatusStep> steps) {
    final normalized = status == 'delivered' ? 'completed' : status;
    final idx = steps.indexWhere((s) => s.key == normalized);
    return idx >= 0 ? idx : 0;
  }
}

class _StatusStep {
  const _StatusStep(this.key, this.label);
  final String key;
  final String label;
}

class _PaymentBadge extends StatelessWidget {
  const _PaymentBadge({required this.paymentStatus});
  final String paymentStatus;

  @override
  Widget build(BuildContext context) {
    final isVerified = paymentStatus == 'verified' || paymentStatus == 'paid';
    final isAwaiting = paymentStatus == 'awaiting_verification';
    final color = isVerified
        ? AppColors.success
        : (isAwaiting ? AppColors.warning : context.textSecondary);
    final label = isVerified
        ? context.tr('دفع مؤكد', 'Paid')
        : (isAwaiting
            ? context.tr('قيد المراجعة', 'Verifying')
            : context.tr('دفع عند الاستلام/معلق', 'Pending'));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.chip,
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall
            .copyWith(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({
    required this.label,
    required this.value,
    this.isBold = false,
    this.color,
  });

  final String label;
  final String value;
  final bool isBold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: (isBold ? AppTypography.titleSmall : AppTypography.bodySmall)
                .copyWith(color: isBold ? context.textPrimary : context.textSecondary),
          ),
          Text(
            value,
            style: (isBold ? AppTypography.priceTag : AppTypography.bodySmall)
                .copyWith(
              color: color ?? (isBold ? AppColors.primary : context.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
