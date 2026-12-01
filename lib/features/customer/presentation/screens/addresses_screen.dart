import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/domain/entities/address.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_loading.dart';
import '../providers/address_providers.dart';

class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addressesAsync = ref.watch(userAddressesProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('عناويني', 'My Addresses')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(RouteNames.addAddress),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(context.tr('إضافة عنوان', 'Add Address')),
      ),
      body: addressesAsync.when(
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل العناوين', 'Failed to load addresses'),
          onRetry: () => ref.invalidate(userAddressesProvider),
        ),
        data: (addresses) {
          if (addresses.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.location_off_outlined,
                        size: 64, color: context.textMuted),
                    const SizedBox(height: 16),
                    Text(
                      context.tr(
                        'لا توجد عناوين محفوظة بعد',
                        'No saved addresses yet',
                      ),
                      style: AppTypography.titleMedium
                          .copyWith(color: context.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr(
                        'أضيفي عنوانك لتسهيل التوصيل وحساب المسافة بدقة',
                        'Save an address for faster checkout and accurate delivery range.',
                      ),
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textSecondary),
                    ),
                    const SizedBox(height: 24),
                    AppButton(
                      label: context.tr('إضافة عنوان على الخريطة', 'Add Address on Map'),
                      icon: const Icon(Icons.map_outlined, size: 18),
                      onPressed: () => context.push(RouteNames.addAddress),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: addresses.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, idx) {
              final address = addresses[idx];
              return _AddressCard(address: address);
            },
          );
        },
      ),
    );
  }
}

class _AddressCard extends ConsumerWidget {
  const _AddressCard({required this.address});
  final Address address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: AppRadius.card,
        border: Border.all(
          color: address.isDefault ? AppColors.primary : context.borderCol,
          width: address.isDefault ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                address.isDefault ? Icons.home_rounded : Icons.location_on_outlined,
                color: address.isDefault ? AppColors.primary : context.textSecondary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  address.label,
                  style: AppTypography.titleSmall.copyWith(
                    color: context.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (address.isDefault)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: AppRadius.chip,
                  ),
                  child: Text(
                    context.tr('الافتراضي', 'Default'),
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            address.shortDisplay,
            style: AppTypography.bodyMedium.copyWith(color: context.textSecondary),
          ),
          if (address.buildingDetails != null &&
              address.buildingDetails!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              address.buildingDetails!,
              style: AppTypography.bodySmall.copyWith(color: context.textMuted),
            ),
          ],
          if (address.latitude != null && address.longitude != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.gps_fixed_rounded,
                    size: 13, color: AppColors.accent),
                const SizedBox(width: 4),
                Text(
                  'GPS: ${address.latitude!.toStringAsFixed(4)}, ${address.longitude!.toStringAsFixed(4)}',
                  style: AppTypography.labelSmall
                      .copyWith(color: AppColors.accent),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (!address.isDefault)
                TextButton.icon(
                  onPressed: () =>
                      ref.read(addressServiceProvider).setDefault(address.id),
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: Text(context.tr('تعيين كافتراضي', 'Set Default')),
                ),
              const Spacer(),
              IconButton(
                tooltip: context.tr('تعديل', 'Edit'),
                onPressed: () => context.push(
                  RouteNames.addAddress,
                  extra: address,
                ),
                icon: Icon(Icons.edit_outlined,
                    size: 20, color: context.textSecondary),
              ),
              IconButton(
                tooltip: context.tr('حذف', 'Delete'),
                onPressed: () async {
                  await ref
                      .read(addressServiceProvider)
                      .deleteAddress(address.id);
                  if (context.mounted) {
                    context.showSnack(
                      context.tr('تم حذف العنوان', 'Address deleted'),
                    );
                  }
                },
                icon: const Icon(Icons.delete_outline,
                    size: 20, color: AppColors.error),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
