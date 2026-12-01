import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/address_map_picker.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/vendor_providers.dart';

class VendorBizProfileScreen extends ConsumerStatefulWidget {
  const VendorBizProfileScreen({super.key});

  @override
  ConsumerState<VendorBizProfileScreen> createState() =>
      _VendorBizProfileScreenState();
}

class _VendorBizProfileScreenState
    extends ConsumerState<VendorBizProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _areaCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _radiusCtrl = TextEditingController(text: '12');
  final _openCtrl = TextEditingController(text: '09:00');
  final _closeCtrl = TextEditingController(text: '23:00');

  String? _selectedGov;
  String? _logoUrl;
  bool _offersDelivery = true;
  bool _offersPickup = false;
  bool _isOpen = true;
  double? _lat;
  double? _lng;
  bool _isLoading = false;
  bool _initialized = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _areaCtrl.dispose();
    _feeCtrl.dispose();
    _radiusCtrl.dispose();
    _openCtrl.dispose();
    _closeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 65,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > 350 * 1024) {
        if (mounted) {
          context.showSnack(
            context.tr(
              'الصورة كبيرة، يرجى اختيار صورة أقل من 350 كيلوبايت',
              'Image exceeds 350KB size limit',
            ),
            isError: true,
          );
        }
        return;
      }
      final uri = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      setState(() => _logoUrl = uri);
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر اختيار الصورة', 'Could not pick image'),
          isError: true,
        );
      }
    }
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().length < 2) {
      context.showSnack(
        context.tr('يرجى إدخال اسم المطبخ (حرفان على الأقل)',
            'Kitchen name is required'),
        isError: true,
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final auth = ref.read(firebaseAuthProvider);
      final db = ref.read(firebaseDatabaseProvider);
      final userId =
          auth.currentUser?.uid ?? ref.read(currentProfileProvider)?.id;
      if (userId == null) {
        if (mounted) {
          context.showSnack(
            context.tr('يجب تسجيل الدخول أولاً', 'Sign in required'),
            isError: true,
          );
        }
        return;
      }

      final shopName = _nameCtrl.text.trim();
      final fee = double.tryParse(_feeCtrl.text.trim()) ?? 20.0;
      final radius = double.tryParse(_radiusCtrl.text.trim()) ?? 12.0;

      await db.ref('vendors/$userId').update({
        'id': userId,
        'owner_id': userId,
        'shop_name': shopName,
        'business_name': shopName,
        'description':
            _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'logo_url': _logoUrl,
        'cover_image': _logoUrl,
        'governorate': _selectedGov ?? AppConstants.cairoGovernorate,
        'area': _areaCtrl.text.trim().isEmpty ? null : _areaCtrl.text.trim(),
        'offers_delivery': _offersDelivery,
        'delivery_available': _offersDelivery,
        'offers_pickup': _offersPickup,
        'pickup_available': _offersPickup,
        'delivery_fee': fee < 0 ? 0 : fee,
        'delivery_radius_km': radius > 0 ? radius : 12.0,
        'is_open': _isOpen,
        'business_hours': {
          'open': _openCtrl.text.trim().isEmpty ? '09:00' : _openCtrl.text.trim(),
          'close':
              _closeCtrl.text.trim().isEmpty ? '23:00' : _closeCtrl.text.trim(),
        },
        if (_lat != null) 'latitude': _lat,
        if (_lng != null) 'longitude': _lng,
        'updated_at': DateTime.now().toIso8601String(),
      });

      if (!mounted) return;
      context.showSnack(
        context.tr('تم حفظ إعدادات المطبخ بنجاح ✓', 'Kitchen profile saved ✓'),
      );
      ref.invalidate(myVendorProfileProvider);
    } catch (e) {
      if (!mounted) return;
      context.showSnack(
        context.tr('تعذر حفظ البيانات: $e', 'Save failed: $e'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(myVendorProfileProvider);
    final isAr = context.isAr;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('إعدادات المتجر والمطبخ', 'Kitchen Profile')),
        actions: [
          IconButton(
            tooltip: context.tr('المظهر', 'Theme'),
            icon: Icon(
              context.isDark
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
            ),
            onPressed: () => ref.read(themeModeProvider.notifier).toggleTheme(),
          ),
          TextButton(
            onPressed: () => ref.read(localeProvider.notifier).toggleLocale(),
            child: Text(isAr ? 'EN' : 'عربي'),
          ),
        ],
      ),
      body: profileAsync.when(
        data: (vendor) {
          if (!_initialized && vendor != null) {
            _nameCtrl.text = vendor.name;
            _descCtrl.text = vendor.description ?? '';
            _areaCtrl.text = vendor.area ?? '';
            _feeCtrl.text = vendor.deliveryFee?.toStringAsFixed(0) ?? '20';
            _radiusCtrl.text =
                vendor.deliveryRadiusKm?.toStringAsFixed(0) ?? '12';
            _openCtrl.text = vendor.openTime ?? '09:00';
            _closeCtrl.text = vendor.closeTime ?? '23:00';
            _selectedGov = AppConstants.egyptGovernorates
                    .contains(vendor.governorate)
                ? vendor.governorate
                : AppConstants.cairoGovernorate;
            _logoUrl = vendor.logoUrl;
            _offersDelivery = vendor.offersDelivery;
            _offersPickup = vendor.offersPickup;
            _isOpen = vendor.isOpen;
            _lat = vendor.latitude ?? LocationService.defaultCairoLat;
            _lng = vendor.longitude ?? LocationService.defaultCairoLng;
            _initialized = true;
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kitchen Logo Picker
                Center(
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(56),
                        child: AppSmartImage(
                          imageUrl: _logoUrl ?? '',
                          width: 108,
                          height: 108,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.primary,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.camera_alt_rounded,
                                size: 18, color: Colors.white),
                            onPressed: _pickLogo,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                Container(
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: context.borderCol),
                  ),
                  child: SwitchListTile(
                    value: _isOpen,
                    activeColor: AppColors.success,
                    onChanged: (v) => setState(() => _isOpen = v),
                    title: Text(
                      context.tr('المطبخ مفتوح لاستقبال الطلبات',
                          'Kitchen Open for Orders'),
                      style: AppTypography.titleSmall
                          .copyWith(color: context.textPrimary),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                AppTextField(
                  controller: _nameCtrl,
                  label: context.tr('اسم المطبخ / المتجر', 'Kitchen Name'),
                  prefix: const Icon(Icons.store_outlined, size: 20),
                ),
                const SizedBox(height: 14),
                AppTextField(
                  controller: _descCtrl,
                  label: context.tr('وصف وتخصص المطبخ', 'Kitchen Description'),
                  maxLines: 3,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: AppConstants.egyptGovernorates.contains(_selectedGov)
                      ? _selectedGov
                      : AppConstants.cairoGovernorate,
                  decoration: InputDecoration(
                    labelText: context.tr('المحافظة', 'Governorate'),
                    prefixIcon: const Icon(Icons.map_outlined, size: 20),
                  ),
                  items: AppConstants.egyptGovernorates
                      .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedGov = v),
                ),
                const SizedBox(height: 14),
                AppTextField(
                  controller: _areaCtrl,
                  label: context.tr('المنطقة / الحي', 'District / Area'),
                  prefix: const Icon(Icons.location_on_outlined, size: 20),
                ),
                const SizedBox(height: 14),

                // Business Hours
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _openCtrl,
                        label: context.tr('ساعة الفتح', 'Opens At'),
                        hint: '09:00',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppTextField(
                        controller: _closeCtrl,
                        label: context.tr('ساعة الإغلاق', 'Closes At'),
                        hint: '23:00',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                Text(
                  context.tr('موقع المطبخ على الخريطة', 'Kitchen GPS Location'),
                  style: AppTypography.titleSmall
                      .copyWith(color: context.textPrimary),
                ),
                const SizedBox(height: 8),
                AddressMapPicker(
                  height: 190,
                  initialLat: _lat,
                  initialLng: _lng,
                  onLocationChanged: (lat, lng) {
                    _lat = lat;
                    _lng = lng;
                  },
                ),
                const SizedBox(height: 16),

                Text(
                  context.tr('خيارات التوصيل', 'Delivery Options'),
                  style: AppTypography.titleMedium
                      .copyWith(color: context.textPrimary),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: Text(
                    context.tr('توصيل للعميل', 'Home Delivery'),
                    style: TextStyle(color: context.textPrimary),
                  ),
                  value: _offersDelivery,
                  onChanged: (v) => setState(() => _offersDelivery = v),
                  activeColor: AppColors.primary,
                ),
                SwitchListTile(
                  title: Text(
                    context.tr('استلام من المطبخ', 'Self Pickup'),
                    style: TextStyle(color: context.textPrimary),
                  ),
                  value: _offersPickup,
                  onChanged: (v) => setState(() => _offersPickup = v),
                  activeColor: AppColors.primary,
                ),
                if (_offersDelivery) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: _feeCtrl,
                          label: context.tr('رسوم التوصيل (ج.م)', 'Delivery Fee'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppTextField(
                          controller: _radiusCtrl,
                          label: context.tr('نطاق التوصيل (كم)', 'Radius (km)'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 24),
                AppButton(
                  label: context.tr('حفظ التغييرات', 'Save Changes'),
                  onPressed: _save,
                  isLoading: _isLoading,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => context.push(RouteNames.support),
                  icon: const Icon(Icons.support_agent_outlined),
                  label: Text(context.tr('تواصل مع الدعم', 'Support')),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    await ref.read(authProvider.notifier).signOut();
                    if (context.mounted) context.go(RouteNames.login);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(context.tr('تسجيل الخروج', 'Logout')),
                ),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr(
            'تعذر تحميل بيانات المتجر',
            'Failed to load kitchen profile',
          ),
        ),
      ),
    );
  }
}
