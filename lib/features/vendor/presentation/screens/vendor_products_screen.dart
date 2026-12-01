import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../../../../core/data/demo_data_service.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../customer/presentation/providers/customer_providers.dart';
import '../providers/vendor_providers.dart';

class VendorProductsScreen extends ConsumerWidget {
  const VendorProductsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(myProductsProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('منتجاتي', 'My Dishes')),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => context.push('${RouteNames.vendorProducts}/add'),
          ),
        ],
      ),
      body: productsAsync.when(
        data: (products) {
          if (products.isEmpty) {
            return AppEmptyWidget(
              message: 'لا توجد منتجات بعد\nأضف أول منتجاتك الآن',
              icon: Icons.inventory_2_outlined,
              actionLabel: 'إضافة منتج',
              onAction: () => context.push('${RouteNames.vendorProducts}/add'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: products.length,
            itemBuilder: (_, i) {
              final p = products[i];
              return _ProductTile(
                product: p,
                onEdit: () => context
                    .push('${RouteNames.vendorProducts}/${p['id']}/edit'),
                onDelete: () => _confirmDelete(context, ref, p),
                onToggle: () async {
                  final newAvailable = !(p['is_available'] as bool? ?? true);
                  DemoDataService.instance.toggleProductAvailability(
                      p['id'] as String, newAvailable);
                  try {
                    final db = ref.read(firebaseDatabaseProvider);
                    await db.ref('products/${p['id']}').update({
                      'is_available': newAvailable,
                      'updated_at': DateTime.now().toIso8601String(),
                    });
                  } catch (_) {}
                  ref.invalidate(myProductsProvider);
                  ref.invalidate(allProductsProvider);
                  ref.invalidate(featuredProductsProvider);
                  ref.invalidate(popularProductsProvider);
                },
              );
            },
          );
        },
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: 'تعذر تحميل المنتجات',
          onRetry: () => ref.invalidate(myProductsProvider),
        ),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> product,
  ) {
    final mealName = product['name'] as String? ?? 'هذه الأكلة';
    final productId = product['id'] as String;

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_forever_rounded,
                color: AppColors.error, size: 28),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'حذف الأكلة من المنيو',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'هل أنت متأكد من رغبتك في حذف "$mealName" من قائمة الطعام؟',
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warning.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.warning.withOpacity(0.3)),
              ),
              child: Row(
                children: const [
                  Icon(Icons.info_outline, color: AppColors.warning, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'سيتم إخفاء الوجبة فوراً من تطبيق العملاء، مع الحفاظ الكامل على سجل الطلبات السابقة.',
                      style: TextStyle(fontSize: 11, color: Colors.black87),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              try {
                await ref
                    .read(vendorProductServiceProvider)
                    .deleteMeal(productId);
                if (context.mounted) {
                  context.showSnack('تم حذف "$mealName" من المنيو بنجاح ✓');
                }
              } catch (e) {
                if (context.mounted) {
                  context.showSnack('حدث خطأ: $e', isError: true);
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('تأكيد الحذف'),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });
  final Map<String, dynamic> product;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggle;

  Widget _buildImage(String? url) {
    return AppSmartImage(
      imageUrl: url,
      width: 70,
      height: 70,
      fit: BoxFit.cover,
      borderRadius: AppRadius.chip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAvailable = product['is_available'] as bool? ?? true;
    final imageUrl = product['image_url'] as String?;

    return Opacity(
      opacity: isAvailable ? 1.0 : 0.6,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: AppRadius.card,
          border: Border.all(color: context.borderCol),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _buildImage(imageUrl),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product['name'] as String,
                      style: AppTypography.titleSmall
                          .copyWith(color: context.textPrimary)),
                  Text(
                    '${(product['price'] as num).toStringAsFixed(0)} ج.م',
                    style: AppTypography.labelMedium
                        .copyWith(color: AppColors.primary),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: isAvailable
                          ? AppColors.success.withOpacity(0.1)
                          : AppColors.error.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isAvailable ? 'متاح' : 'غير متاح',
                      style: AppTypography.labelSmall.copyWith(
                        color:
                            isAvailable ? AppColors.success : AppColors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: onEdit,
                      color: AppColors.primary,
                      tooltip: 'تعديل الوجبة',
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: onDelete,
                      color: AppColors.error,
                      tooltip: 'حذف الوجبة',
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Switch(
                  value: isAvailable,
                  onChanged: (_) => onToggle(),
                  activeColor: AppColors.success,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
