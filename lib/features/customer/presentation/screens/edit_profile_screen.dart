import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _areaCtrl;
  late String _governorate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = ref.read(currentProfileProvider);
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _phoneCtrl = TextEditingController(text: p?.phone ?? '');
    _areaCtrl = TextEditingController(text: p?.area ?? '');
    _governorate = p?.governorate ?? AppConstants.cairoGovernorate;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _areaCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final err = await ref.read(authProvider.notifier).updateProfile(
          fullName: _nameCtrl.text,
          phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
          governorate: _governorate,
          area: _areaCtrl.text.trim(),
        );

    if (!mounted) return;
    setState(() => _saving = false);

    if (err != null) {
      context.showSnack(err, isError: true);
    } else {
      context.showSnack(
        context.tr('تم تحديث بيانات الحساب بنجاح', 'Profile updated'),
      );
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('تعديل الحساب', 'Edit Profile')),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (profile?.email != null) ...[
                Text(
                  profile!.email!,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium
                      .copyWith(color: context.textSecondary),
                ),
                const SizedBox(height: 16),
              ],
              AppTextField(
                controller: _nameCtrl,
                label: context.tr('الاسم بالكامل', 'Full Name'),
                prefix: const Icon(Icons.person_outline),
                validator: (v) => v == null || v.trim().length < 2
                    ? context.tr('أدخلي الاسم الكامل', 'Enter full name')
                    : null,
              ),
              const SizedBox(height: 14),
              AppTextField(
                controller: _phoneCtrl,
                label: context.tr('رقم الموبايل', 'Phone Number'),
                hint: '01012345678',
                keyboardType: TextInputType.phone,
                prefix: const Icon(Icons.phone_outlined),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  if (!Validators.isValidEgyptianMobileNumber(v.trim())) {
                    return context.tr(
                      'رقم مصري غير صحيح',
                      'Invalid Egyptian mobile number',
                    );
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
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
              const SizedBox(height: 14),
              AppTextField(
                controller: _areaCtrl,
                label: context.tr('المنطقة', 'Area / District'),
                prefix: const Icon(Icons.location_city_outlined),
              ),
              const SizedBox(height: 28),
              AppButton(
                label: context.tr('حفظ التعديلات', 'Save Changes'),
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
