import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../providers/customer_providers.dart';

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('سلة المشتريات', 'My Cart')),
        actions: [
          if (!cart.isEmpty)
            TextButton(
              onPressed: () => ref.read(cartProvider.notifier).clear(),
              child: Text(
                context.tr('إفراغ', 'Clear'),
                style: const TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: cart.isEmpty
          ? AppEmptyWidget(
              message: context.tr(
                'سلتك فارغة حالياً\nأضيفي وجبات بيتية شهية من الرئيسية',
                'Your cart is empty\nAdd delicious homemade dishes from Home',
              ),
              icon: Icons.shopping_cart_outlined,
            )
          : Column(
              children: [
                if (cart.isMultiVendor)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: AppRadius.medium,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.store_rounded,
                            color: AppColors.primary, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.tr(
                              'طلبك يجمع أصنافاً من ${cart.vendorIds.length} مطابخ في فاتورة واحدة',
                              'Combining dishes from ${cart.vendorIds.length} kitchens in one order',
                            ),
                            style: AppTypography.bodySmall
                                .copyWith(color: context.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: cart.items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, idx) {
                      final entry = cart.items.values.elementAt(idx);
                      final product = entry.product;
                      final maxQty = product.availableQuantity ?? 50;

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.cardBg,
                          borderRadius: AppRadius.card,
                          border: Border.all(color: context.borderCol),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: AppRadius.medium,
                              child: AppSmartImage(
                                imageUrl: product.imageUrl ?? '',
                                width: 68,
                                height: 68,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    context.isAr
                                        ? product.name
                                        : (product.nameEn ?? product.name),
                                    style: AppTypography.titleSmall
                                        .copyWith(color: context.textPrimary),
                                  ),
                                  Text(
                                    product.vendorName,
                                    style: AppTypography.bodySmall
                                        .copyWith(color: context.textSecondary),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${(product.effectivePrice * entry.quantity).toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                                    style: AppTypography.priceTag,
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    entry.quantity == 1
                                        ? Icons.delete_outline
                                        : Icons.remove_circle_outline,
                                    color: entry.quantity == 1
                                        ? AppColors.error
                                        : context.textSecondary,
                                  ),
                                  onPressed: () => ref
                                      .read(cartProvider.notifier)
                                      .updateQuantity(
                                          product.id, entry.quantity - 1),
                                ),
                                Text(
                                  '${entry.quantity}',
                                  style: AppTypography.titleSmall
                                      .copyWith(color: context.textPrimary),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline,
                                      color: AppColors.primary),
                                  onPressed: entry.quantity < maxQty
                                      ? () => ref
                                          .read(cartProvider.notifier)
                                          .updateQuantity(
                                              product.id, entry.quantity + 1)
                                      : null,
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    border: Border(top: BorderSide(color: context.borderCol)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                context.tr('المجموع الفرعي', 'Subtotal'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodyMedium
                                    .copyWith(color: context.textSecondary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${cart.subtotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                              style: AppTypography.titleMedium
                                  .copyWith(color: context.textPrimary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                context.tr('رسوم التوصيل التقديرية', 'Est. Delivery'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodySmall
                                    .copyWith(color: context.textSecondary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${cart.estimatedDeliveryFee.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                              style: AppTypography.bodySmall
                                  .copyWith(color: context.textSecondary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AppButton(
                          label: context.tr(
                            'إتمام الطلب (${(cart.totalAfterDiscount + cart.estimatedDeliveryFee).toStringAsFixed(0)} ج.م)',
                            'Proceed to Checkout (${(cart.totalAfterDiscount + cart.estimatedDeliveryFee).toStringAsFixed(0)} EGP)',
                          ),
                          onPressed: () => context.push('/cart/checkout'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
