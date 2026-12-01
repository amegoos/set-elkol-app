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
import '../../../../core/widgets/app_smart_image.dart';
import '../providers/customer_providers.dart';

class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.productId,
    required this.vendorId,
  });

  final String productId;
  final String vendorId;

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  int _quantity = 1;
  bool _togglingFav = false;

  Future<void> _toggleFavorite(String productId, bool currentFav) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) {
      context.showSnack(
        context.tr(
          'سجلي الدخول أولاً لحفظ المفضلة',
          'Please sign in to save favorites',
        ),
        isError: true,
      );
      return;
    }

    setState(() => _togglingFav = true);
    try {
      final favRef =
          ref.read(firebaseDatabaseProvider).ref('favorites/${user.uid}/$productId');
      if (currentFav) {
        await favRef.remove();
        if (mounted) {
          context.showSnack(
            context.tr('تمت الإزالة من المفضلة', 'Removed from favorites'),
          );
        }
      } else {
        await favRef.set(true);
        if (mounted) {
          context.showSnack(
            context.tr('تمت الإضافة للمفضلة ♥', 'Added to favorites ♥'),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر تحديث المفضلة', 'Failed to update favorite'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _togglingFav = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(enrichedProductsProvider);
    final isFav = ref.watch(isFavoriteProvider(widget.productId));
    final reviewsAsync = ref.watch(productReviewsProvider(widget.productId));

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      body: productsAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الوجبة', 'Could not load meal'),
        ),
        data: (all) {
          final product = all.where((p) => p.id == widget.productId).firstOrNull;
          if (product == null || product.isDeleted) {
            return Scaffold(
              backgroundColor: context.scaffoldBg,
              appBar: AppBar(),
              body: AppEmptyWidget(
                message: context.tr(
                  'هذه الوجبة لم تعد متاحة في المنيو',
                  'This meal is no longer available',
                ),
                icon: Icons.no_food_outlined,
              ),
            );
          }

          final maxQty = product.availableQuantity ?? 50;
          final reviews = reviewsAsync.asData?.value ?? const [];

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 280,
                pinned: true,
                actions: [
                  IconButton(
                    icon: _togglingFav
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFav ? AppColors.primary : null,
                          ),
                    onPressed: _togglingFav
                        ? null
                        : () => _toggleFavorite(product.id, isFav),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: AppSmartImage(
                    imageUrl: product.imageUrl ?? '',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Tags
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (product.isFeatured)
                            _Tag(
                              label: context.tr('مميز ⭐', 'Featured ⭐'),
                              color: AppColors.primary,
                            ),
                          if (product.isVegetarian)
                            _Tag(
                              label: context.tr('أكل صحي 🥗', 'Healthy 🥗'),
                              color: AppColors.accent,
                            ),
                          if (product.isSpicy)
                            _Tag(
                              label: context.tr('سبايسي 🌶️', 'Spicy 🌶️'),
                              color: Colors.deepOrange,
                            ),
                          if (!product.inStock)
                            _Tag(
                              label: context.tr('غير متاح حالياً', 'Out of stock'),
                              color: AppColors.error,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Text(
                        context.isAr
                            ? product.name
                            : (product.nameEn ?? product.name),
                        style: AppTypography.headlineSmall
                            .copyWith(color: context.textPrimary),
                      ),
                      const SizedBox(height: 8),

                      Row(
                        children: [
                          Text(
                            '${product.effectivePrice.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                            style: AppTypography.headlineSmall.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (product.discountPrice != null &&
                              product.discountPrice! > 0 &&
                              product.discountPrice! < product.price) ...[
                            const SizedBox(width: 8),
                            Text(
                              '${product.price.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                              style: AppTypography.bodyMedium.copyWith(
                                decoration: TextDecoration.lineThrough,
                                color: context.textMuted,
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (product.preparationTimeMinutes != null)
                            Row(
                              children: [
                                Icon(Icons.schedule_rounded,
                                    size: 16, color: context.textSecondary),
                                const SizedBox(width: 4),
                                Text(
                                  context.tr(
                                    '${product.preparationTimeMinutes} دقيقة',
                                    '${product.preparationTimeMinutes} mins',
                                  ),
                                  style: AppTypography.bodySmall
                                      .copyWith(color: context.textSecondary),
                                ),
                              ],
                            ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Clickable Vendor Kitchen Card
                      InkWell(
                        borderRadius: AppRadius.card,
                        onTap: () =>
                            context.push('/home/vendor/${product.vendorId}'),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: context.cardBg,
                            borderRadius: AppRadius.card,
                            border: Border.all(color: context.borderCol),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.storefront_rounded,
                                  color: AppColors.accent, size: 24),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product.vendorName,
                                      style: AppTypography.titleSmall
                                          .copyWith(color: context.textPrimary),
                                    ),
                                    Text(
                                      context.tr(
                                        'اضغطي لزيارة صفحة المطبخ والمنيو',
                                        'Tap to view kitchen storefront',
                                      ),
                                      style: AppTypography.bodySmall.copyWith(
                                          color: context.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.arrow_forward_ios_rounded,
                                  size: 14, color: context.textMuted),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 18),

                      if (product.description != null &&
                          product.description!.isNotEmpty) ...[
                        Text(
                          context.tr('الوصف', 'Description'),
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          product.description!,
                          style: AppTypography.bodyMedium.copyWith(
                            color: context.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      if (product.ingredients != null &&
                          product.ingredients!.isNotEmpty) ...[
                        Text(
                          context.tr('المكونات', 'Ingredients'),
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          product.ingredients!,
                          style: AppTypography.bodyMedium
                              .copyWith(color: context.textSecondary),
                        ),
                        const SizedBox(height: 16),
                      ],

                      if (product.allergens != null &&
                          product.allergens!.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.12),
                            borderRadius: AppRadius.medium,
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.warning_amber_rounded,
                                  color: AppColors.warning, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${context.tr('مسببات الحساسية:', 'Allergens:')} ${product.allergens}',
                                  style: AppTypography.bodySmall
                                      .copyWith(color: context.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Quantity selector
                      if (product.inStock) ...[
                        Row(
                          children: [
                            Text(
                              context.tr('الكمية', 'Quantity'),
                              style: AppTypography.titleSmall
                                  .copyWith(color: context.textPrimary),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: _quantity > 1
                                  ? () => setState(() => _quantity--)
                                  : null,
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            Text(
                              '$_quantity',
                              style: AppTypography.titleMedium
                                  .copyWith(color: context.textPrimary),
                            ),
                            IconButton(
                              onPressed: _quantity < maxQty
                                  ? () => setState(() => _quantity++)
                                  : null,
                              icon: const Icon(Icons.add_circle_outline,
                                  color: AppColors.primary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],

                      AppButton(
                        label: product.inStock
                            ? context.tr(
                                'أضف للسلة (${(product.effectivePrice * _quantity).toStringAsFixed(0)} ج.م)',
                                'Add to Cart (${(product.effectivePrice * _quantity).toStringAsFixed(0)} EGP)',
                              )
                            : context.tr(
                                'غير متاح حالياً للطلب',
                                'Currently Unavailable',
                              ),
                        onPressed: product.inStock
                            ? () {
                                ref
                                    .read(cartProvider.notifier)
                                    .addItem(product, quantity: _quantity);
                                context.showSnack(context.tr(
                                  'تمت الإضافة إلى السلة ✓',
                                  'Added to cart ✓',
                                ));
                              }
                            : null,
                      ),

                      const SizedBox(height: 24),

                      // Reviews section
                      Text(
                        context.tr(
                          'تقييمات العملاء (${reviews.length})',
                          'Customer Reviews (${reviews.length})',
                        ),
                        style: AppTypography.titleMedium
                            .copyWith(color: context.textPrimary),
                      ),
                      const SizedBox(height: 10),
                      if (reviews.isEmpty)
                        Text(
                          context.tr(
                            'لا توجد تقييمات لهذه الوجبة بعد',
                            'No reviews yet for this dish',
                          ),
                          style: AppTypography.bodySmall
                              .copyWith(color: context.textSecondary),
                        )
                      else
                        ...reviews.take(10).map((r) {
                          final rating = (r['rating'] as num?)?.toInt() ?? 5;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: context.cardBg,
                              borderRadius: AppRadius.medium,
                              border: Border.all(color: context.borderCol),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      (r['customer_name'] ?? 'عميل').toString(),
                                      style: AppTypography.labelLarge
                                          .copyWith(color: context.textPrimary),
                                    ),
                                    const Spacer(),
                                    const Icon(Icons.star_rounded,
                                        color: AppColors.starActive, size: 16),
                                    const SizedBox(width: 2),
                                    Text(
                                      '$rating',
                                      style: AppTypography.labelSmall
                                          .copyWith(color: context.textPrimary),
                                    ),
                                  ],
                                ),
                                if (r['comment'] != null &&
                                    r['comment'].toString().isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    r['comment'].toString(),
                                    style: AppTypography.bodySmall
                                        .copyWith(color: context.textSecondary),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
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
