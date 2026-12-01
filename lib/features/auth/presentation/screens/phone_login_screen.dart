import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_button.dart';
import '../providers/auth_provider.dart';

/// Screen for entering an Egyptian phone number to receive a Firebase SMS OTP.
class PhoneLoginScreen extends ConsumerStatefulWidget {
  const PhoneLoginScreen({super.key});

  @override
  ConsumerState<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends ConsumerState<PhoneLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  bool _isLoading = false;

  final String _selectedCountryCode = '+20';

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final rawPhone = _phoneController.text.trim();
    final formattedPhone = Validators.formatEgyptianPhoneForSupabase(rawPhone);

    final error = await ref
        .read(authProvider.notifier)
        .signInWithPhoneOtp(phone: formattedPhone);

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (error != null) {
      context.showSnack(error, isError: true);
    } else {
      context.showSnack(context.tr(
        'تم إرسال رمز التحقق بنجاح إلى هاتفك',
        'Verification code sent to your phone',
      ));
      context.push(RouteNames.phoneOtp, extra: formattedPhone);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: context.textPrimary),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 450),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                bottom: mediaQuery.viewInsets.bottom + 24,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 10),

                    // Icon Badge
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.phone_iphone_rounded,
                          color: AppColors.primary,
                          size: 38,
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Title
                    Text(
                      context.tr(
                        'تسجيل الدخول برقم الموبايل',
                        'Sign in with Mobile Number',
                      ),
                      style: AppTypography.headlineMedium.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 8),

                    // Subtitle
                    Text(
                      context.tr(
                        'أدخل رقم هاتفك لتسجيل الدخول أو إنشاء حساب جديد في ست الكل',
                        'Enter your Egyptian phone number to receive a verification code',
                      ),
                      style: AppTypography.bodyMedium.copyWith(
                        color: context.textSecondary,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 28),

                    // Country Code & Phone Input Container
                    Container(
                      decoration: BoxDecoration(
                        color: context.cardBg,
                        borderRadius: AppRadius.card,
                        border: Border.all(color: context.borderCol),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: context.surfaceSubtle,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: context.borderCol),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('🇪🇬',
                                    style: TextStyle(fontSize: 18)),
                                const SizedBox(width: 6),
                                Text(
                                  _selectedCountryCode,
                                  style: AppTypography.labelLarge.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: context.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              textDirection: TextDirection.ltr,
                              style: AppTypography.bodyLarge.copyWith(
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.0,
                                color: context.textPrimary,
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                hintText: '01012345678',
                                hintStyle: AppTypography.bodyLarge.copyWith(
                                  color: context.textMuted,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return context.tr(
                                      'أدخل رقم الموبايل', 'Enter phone number');
                                }
                                if (!Validators.isValidEgyptianMobileNumber(
                                    v.trim())) {
                                  return context.tr(
                                    'رقم مصري غير صحيح (010, 011, 012, 015)',
                                    'Invalid Egyptian mobile number',
                                  );
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Hint
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline,
                              size: 16, color: context.textSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              context.tr(
                                'مثال: 01012345678 أو 01123456789',
                                'Example: 01012345678',
                              ),
                              style: AppTypography.bodySmall
                                  .copyWith(color: context.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 28),

                    // Submit Button
                    AppButton(
                      label:
                          context.tr('إرسال رمز التحقق', 'Send Verification Code'),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      isLoading: _isLoading,
                      onPressed: _sendOtp,
                    ),

                    const SizedBox(height: 20),

                    // Notice
                    Center(
                      child: Text(
                        context.tr(
                          'سنرسل لك رمز تأكيد مكون من 6 أرقام عبر رسالة SMS.',
                          'We will send you a 6-digit SMS verification code.',
                        ),
                        style: AppTypography.bodySmall.copyWith(
                          color: context.textSecondary,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
