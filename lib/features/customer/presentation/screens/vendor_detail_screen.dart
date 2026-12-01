import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../providers/address_providers.dart';
import '../providers/customer_providers.dart';

class VendorDetailScreen extends ConsumerWidget {
  const VendorDetailScreen({super.key, required this.vendorId});
  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vendorAsync = ref.watch(vendorDetailProvider(vendorId));
    final productsAsync = ref.watch(vendorProductsProvider(vendorId));
    final activeAddress = ref.watch(activeDeliveryAddressProvider);
    final locService = ref.watch(locationServiceProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      body: vendorAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr(
            'تعذر تحميل بيانات المطبخ',
            'Failed to load kitchen details',
          ),
        ),
        data: (vendor) {
          if (vendor == null) {
            return AppEmptyWidget(
              message: context.tr('المطبخ غير موجود', 'Kitchen not found'),
            );
          }

          double? distKm;
          bool? inZone;
          if (vendor.latitude != null &&
              vendor.longitude != null &&
              activeAddress?.latitude != null &&
              activeAddress?.longitude != null) {
            distKm = locService.distanceKm(
              vendor.latitude!,
              vendor.longitude!,
              activeAddress!.latitude!,
              activeAddress.longitude!,
            );
            inZone = distKm <= (vendor.deliveryRadiusKm ?? 15.0);
          }

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 210,
                pinned: true,
                title: Text(vendor.name),
                flexibleSpace: FlexibleSpaceBar(
                  background: AppSmartImage(
                    imageUrl: vendor.coverUrl ?? vendor.logoUrl ?? '',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              vendor.name,
                              style: AppTypography.headlineSmall
                                  .copyWith(color: context.textPrimary),
                            ),
                          ),
                          if (vendor.isVerified == true)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(start: 6),
                              child: Icon(Icons.verified_rounded,
                                  color: Colors.blue, size: 22),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (vendor.description != null &&
                          vendor.description!.isNotEmpty)
                        Text(
                          vendor.description!,
                          style: AppTypography.bodyMedium
                              .copyWith(color: context.textSecondary),
                        ),
                      const SizedBox(height: 12),

                      // Kitchen operational banners
                      if (!vendor.isActive)
                        _BannerNote(
                          icon: Icons.block_rounded,
                          text: context.tr(
                            'هذا المطبخ موقوف مؤقتاً من الإدارة',
                            'This kitchen is currently suspended',
                          ),
                          color: AppColors.error,
                        )
                      else if (!vendor.isOpen)
                        _BannerNote(
                          icon: Icons.nightlight_round,
                          text: context.tr(
                            'المطبخ مغلق حالياً لاستقبال الطلبات',
                            'Kitchen is currently closed',
                          ),
                          color: AppColors.warning,
                        ),

                      if (inZone == false)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _BannerNote(
                            icon: Icons.location_off_outlined,
                            text: context.tr(
                              'عنوانك يبعد $distKm كم عن نطاق توصيل المطبخ (${vendor.deliveryRadiusKm ?? 15} كم). يمكنك الاستلام من المطبخ.',
                              'Your address ($distKm km) is outside delivery zone (${vendor.deliveryRadiusKm ?? 15} km). Pickup may still be available.',
                            ),
                            color: AppColors.warning,
                          ),
                        ),

                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (vendor.rating != null && vendor.rating! > 0)
                            _InfoPill(
                              icon: Icons.star_rounded,
                              label: vendor.rating!.toStringAsFixed(1),
                              color: AppColors.starActive,
                            ),
                          if (vendor.deliveryFee != null)
                            _InfoPill(
                              icon: Icons.delivery_dining_rounded,
                              label: context.tr(
                                'توصيل ${vendor.deliveryFee!.toStringAsFixed(0)} ج.م',
                                'Delivery ${vendor.deliveryFee!.toStringAsFixed(0)} EGP',
                              ),
                              color: AppColors.primary,
                            ),
                          if (vendor.openTime != null && vendor.closeTime != null)
                            _InfoPill(
                              icon: Icons.schedule_rounded,
                              label: '${vendor.openTime} - ${vendor.closeTime}',
                              color: AppColors.accent,
                            ),
                          if (distKm != null)
                            _InfoPill(
                              icon: Icons.place_outlined,
                              label: context.tr('$distKm كم', '$distKm km'),
                              color: AppColors.deliveryBadge,
                            ),
                        ],
                      ),

                      const SizedBox(height: 20),
                      Text(
                        context.tr('قائمة الأكلات', 'Kitchen Menu'),
                        style: AppTypography.titleMedium
                            .copyWith(color: context.textPrimary),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
              productsAsync.when(
                loading: () => const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: AppLoadingSpinner(),
                  ),
                ),
                error: (e, _) => const SliverToBoxAdapter(child: SizedBox()),
                data: (products) {
                  if (products.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: AppEmptyWidget(
                          message: context.tr(
                            'لا توجد وجبات متاحة حالياً في هذا المطبخ',
                            'No meals currently available in this kitchen',
                          ),
                        ),
                      ),
                    );
                  }
                  return SliverList.builder(
                    itemCount: products.length,
                    itemBuilder: (_, idx) {
                      final product = products[idx];
                      final canOrder =
                          vendor.isActive && vendor.isOpen && product.inStock;
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: InkWell(
                          borderRadius: AppRadius.card,
                          onTap: () => context.push(
                            '/home/vendor/${vendor.id}/product/${product.id}',
                          ),
                          child: Container(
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
                                    width: 76,
                                    height: 76,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.isAr
                                            ? product.name
                                            : (product.nameEn ?? product.name),
                                        style: AppTypography.titleSmall
                                            .copyWith(color: context.textPrimary),
                                      ),
                                      if (product.description != null)
                                        Text(
                                          product.description!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.bodySmall.copyWith(
                                              color: context.textSecondary),
                                        ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${product.effectivePrice.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                                        style: AppTypography.priceTag,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: canOrder
                                      ? () {
                                          ref
                                              .read(cartProvider.notifier)
                                              .addItem(product);
                                          context.showSnack(context.tr(
                                            'تمت الإضافة للسلة',
                                            'Added to cart',
                                          ));
                                        }
                                      : null,
                                  icon: Icon(
                                    Icons.add_shopping_cart_rounded,
                                    color: canOrder
                                        ? AppColors.primary
                                        : context.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }
}

class _BannerNote extends StatelessWidget {
  const _BannerNote({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.medium,
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(color: context.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.chip,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.labelSmall.copyWith(
              color: context.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
