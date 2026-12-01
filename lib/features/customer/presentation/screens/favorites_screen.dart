import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../providers/customer_providers.dart';

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritesAsync = ref.watch(favoritesProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('المفضلة', 'Favorites')),
      ),
      body: favoritesAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message:
              context.tr('تعذر تحميل المفضلة', 'Failed to load favorites'),
        ),
        data: (items) {
          if (items.isEmpty) {
            return AppEmptyWidget(
              message: context.tr(
                'لم تضيفي أي أكلات إلى المفضلة بعد',
                'No favorite dishes yet',
              ),
              icon: Icons.favorite_border_rounded,
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.78,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: items.length,
            itemBuilder: (_, idx) {
              final product = items[idx];
              return GestureDetector(
                onTap: () => context.push(
                  '/home/vendor/${product.vendorId}/product/${product.id}',
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: context.borderCol),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AppSmartImage(
                              imageUrl: product.imageUrl ?? '',
                              fit: BoxFit.cover,
                            ),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: GestureDetector(
                                onTap: () async {
                                  final uid = ref
                                      .read(firebaseAuthProvider)
                                      .currentUser
                                      ?.uid;
                                  if (uid != null) {
                                    await ref
                                        .read(firebaseDatabaseProvider)
                                        .ref('favorites/$uid/${product.id}')
                                        .remove();
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: context.cardBg.withValues(alpha: 0.9),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.favorite_rounded,
                                    color: AppColors.primary,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.titleSmall
                                  .copyWith(color: context.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              product.vendorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodySmall
                                  .copyWith(color: context.textSecondary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${product.effectivePrice.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                              style: AppTypography.priceTag,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
