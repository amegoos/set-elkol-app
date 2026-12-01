import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/customer_providers.dart';

class RateReviewScreen extends ConsumerStatefulWidget {
  const RateReviewScreen({super.key, required this.orderId});
  final String orderId;

  @override
  ConsumerState<RateReviewScreen> createState() => _RateReviewScreenState();
}

class _RateReviewScreenState extends ConsumerState<RateReviewScreen> {
  final Map<String, int> _ratings = {};
  final _commentCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit(OrderModel order) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    final profile = ref.read(currentProfileProvider);
    if (user == null) {
      context.showSnack(
        context.tr('يجب تسجيل الدخول لإرسال التقييم', 'Login required'),
        isError: true,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final db = ref.read(firebaseDatabaseProvider);
      final nowIso = DateTime.now().toIso8601String();
      final comment = _commentCtrl.text.trim();

      for (final item in order.items) {
        final productId = item['product_id']?.toString() ?? '';
        if (productId.isEmpty) continue;
        final rating = _ratings[productId] ?? 5;
        final revRef = db.ref('reviews/$productId').push();
        await revRef.set({
          'id': revRef.key,
          'order_id': order.id,
          'product_id': productId,
          'customer_id': user.uid,
          'customer_name': profile?.name ?? 'عميل ست الكل',
          'rating': rating,
          if (comment.isNotEmpty) 'comment': comment,
          'created_at': nowIso,
        });
      }

      if (!mounted) return;
      context.showSnack(
        context.tr('شكراً لتقييمك! رأيك يهمنا ❤️', 'Thank you for your review!'),
      );
      context.pop();
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر إرسال التقييم: $e', 'Failed to submit review: $e'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderDetailProvider(widget.orderId));

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('تقييم الطلب', 'Rate Your Order')),
      ),
      body: orderAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل بيانات الطلب', 'Could not load order'),
        ),
        data: (order) {
          if (order == null) {
            return AppEmptyWidget(
              message: context.tr('الطلب غير موجود', 'Order not found'),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr(
                    'كيف كانت تجربتك مع الطلب؟',
                    'How was your homemade meal experience?',
                  ),
                  style: AppTypography.titleMedium
                      .copyWith(color: context.textPrimary),
                ),
                const SizedBox(height: 16),
                ...order.items.map((item) {
                  final pid = item['product_id']?.toString() ?? '';
                  final pname = (item['product_name'] ?? 'وجبة').toString();
                  final stars = _ratings[pid] ?? 5;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pname,
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(5, (idx) {
                            final value = idx + 1;
                            return IconButton(
                              onPressed: () {
                                if (pid.isNotEmpty) {
                                  setState(() => _ratings[pid] = value);
                                }
                              },
                              icon: Icon(
                                value <= stars
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: AppColors.starActive,
                                size: 34,
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
                AppTextField(
                  controller: _commentCtrl,
                  label: context.tr('تعليقك (اختياري)', 'Your Review (Optional)'),
                  hint: context.tr(
                    'أخبرينا عن الطعم والتغليف وموعد التوصيل...',
                    'Share thoughts on taste, packaging, and delivery...',
                  ),
                  maxLines: 3,
                ),
                const SizedBox(height: 24),
                AppButton(
                  label: context.tr('إرسال التقييم', 'Submit Review'),
                  isLoading: _submitting,
                  onPressed: () => _submit(order),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
