import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/domain/entities/address.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/address_map_picker.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../providers/address_providers.dart';

class AddEditAddressScreen extends ConsumerStatefulWidget {
  const AddEditAddressScreen({super.key, this.existingAddress});
  final Address? existingAddress;

  @override
  ConsumerState<AddEditAddressScreen> createState() =>
      _AddEditAddressScreenState();
}

class _AddEditAddressScreenState extends ConsumerState<AddEditAddressScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelCtrl;
  late final TextEditingController _areaCtrl;
  late final TextEditingController _streetCtrl;
  late final TextEditingController _detailsCtrl;
  late String _governorate;
  late bool _isDefault;
  double? _latitude;
  double? _longitude;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final a = widget.existingAddress;
    _labelCtrl = TextEditingController(text: a?.label ?? 'المنزل');
    _areaCtrl = TextEditingController(text: a?.area ?? '');
    _streetCtrl = TextEditingController(text: a?.streetAddress ?? '');
    _detailsCtrl = TextEditingController(text: a?.buildingDetails ?? '');
    _governorate = a?.governorate ?? AppConstants.cairoGovernorate;
    _isDefault = a?.isDefault ?? true;
    _latitude = a?.latitude ?? LocationService.defaultCairoLat;
    _longitude = a?.longitude ?? LocationService.defaultCairoLng;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _areaCtrl.dispose();
    _streetCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final err = await ref.read(addressServiceProvider).saveAddress(
          existingId: widget.existingAddress?.id,
          label: _labelCtrl.text,
          governorate: _governorate,
          area: _areaCtrl.text,
          streetAddress: _streetCtrl.text,
          buildingDetails: _detailsCtrl.text,
          latitude: _latitude,
          longitude: _longitude,
          isDefault: _isDefault,
        );

    if (!mounted) return;
    setState(() => _saving = false);

    if (err != null) {
      context.showSnack(err, isError: true);
    } else {
      context.showSnack(context.tr('تم حفظ العنوان بنجاح', 'Address saved'));
      context.pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingAddress != null;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(
          isEdit
              ? context.tr('تعديل العنوان', 'Edit Address')
              : context.tr('إضافة عنوان جديد', 'Add New Address'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('الموقع على الخريطة', 'Location on Map'),
                style: AppTypography.titleSmall
                    .copyWith(color: context.textPrimary),
              ),
              const SizedBox(height: 8),
              AddressMapPicker(
                initialLat: _latitude,
                initialLng: _longitude,
                onLocationChanged: (lat, lng) {
                  _latitude = lat;
                  _longitude = lng;
                },
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: ['المنزل', 'العمل', 'العائلة'].map((preset) {
                  final selected = _labelCtrl.text == preset;
                  return ChoiceChip(
                    label: Text(preset),
                    selected: selected,
                    onSelected: (_) =>
                        setState(() => _labelCtrl.text = preset),
                    selectedColor: AppColors.primary.withValues(alpha: 0.16),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _labelCtrl,
                label: context.tr('تسمية العنوان', 'Address Label'),
                hint: context.tr('مثال: المنزل أو العمل', 'e.g. Home or Work'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? context.tr('مطلوب', 'Required')
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: AppConstants.governorates.contains(_governorate)
                    ? _governorate
                    : AppConstants.cairoGovernorate,
                decoration: InputDecoration(
                  labelText: context.tr('المحافظة', 'Governorate'),
                ),
                items: AppConstants.governorates
                    .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _governorate = v);
                },
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _areaCtrl,
                label: context.tr('المنطقة / الحي', 'Area / District'),
                hint: context.tr('مثال: مدينة نصر، المعادي...', 'e.g. Nasr City'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? context.tr('مطلوب', 'Required')
                    : null,
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _streetCtrl,
                label: context.tr('اسم الشارع ورقم العقار', 'Street & Building'),
                hint: context.tr('شارع عباس العقاد عمارة 14', 'Street & building no.'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? context.tr('مطلوب', 'Required')
                    : null,
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _detailsCtrl,
                label: context.tr('تفاصيل إضافية (الدور / الشقة)', 'Floor / Apartment'),
                hint: context.tr('الدور الثالث شقة 6 (اختياري)', 'Optional'),
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: context.cardBg,
                  borderRadius: AppRadius.card,
                  border: Border.all(color: context.borderCol),
                ),
                child: SwitchListTile(
                  value: _isDefault,
                  activeColor: AppColors.primary,
                  onChanged: (v) => setState(() => _isDefault = v),
                  title: Text(
                    context.tr(
                      'تعيين كعنوان التوصيل الافتراضي',
                      'Set as default delivery address',
                    ),
                    style: AppTypography.bodyMedium
                        .copyWith(color: context.textPrimary),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              AppButton(
                label: context.tr('حفظ العنوان', 'Save Address'),
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
