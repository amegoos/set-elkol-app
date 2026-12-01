import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../providers/auth_provider.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _isLoading = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    final error =
        await ref.read(authProvider.notifier).resetPassword(_email.text.trim());
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (error != null) {
      context.showSnack(error, isError: true);
    } else {
      setState(() => _sent = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('استعادة كلمة المرور', 'Reset Password')),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: _sent
            ? _SuccessView(email: _email.text, onBack: context.pop)
            : _FormView(
                formKey: _formKey,
                emailController: _email,
                isLoading: _isLoading,
                onSend: _send,
              ),
      ),
    );
  }
}

class _FormView extends StatelessWidget {
  const _FormView({
    required this.formKey,
    required this.emailController,
    required this.isLoading,
    required this.onSend,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController emailController;
  final bool isLoading;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_reset, color: AppColors.primary, size: 48),
          const SizedBox(height: 20),
          Text(
            context.tr(
              'أدخل بريدك الإلكتروني وسنرسل لك رابط إعادة تعيين كلمة المرور.',
              'Enter your email address and we will send you a password reset link.',
            ),
            style: AppTypography.bodyMedium
                .copyWith(color: context.textSecondary),
          ),
          const SizedBox(height: 28),
          AppTextField(
            controller: emailController,
            label: context.tr('البريد الإلكتروني', 'Email Address'),
            hint: 'example@email.com',
            keyboardType: TextInputType.emailAddress,
            prefix: const Icon(Icons.email_outlined, size: 20),
            validator: (v) {
              if (v == null || v.isEmpty) {
                return context.tr(
                    'أدخل البريد الإلكتروني', 'Enter your email address');
              }
              if (!RegExp(r'^[\w-.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(v)) {
                return context.tr(
                    'بريد إلكتروني غير صحيح', 'Invalid email address');
              }
              return null;
            },
          ),
          const SizedBox(height: 24),
          AppButton(
            label: context.tr('إرسال رابط الاسترداد', 'Send Reset Link'),
            onPressed: onSend,
            isLoading: isLoading,
          ),
        ],
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.email, required this.onBack});
  final String email;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.mark_email_read_outlined,
            color: AppColors.success, size: 64),
        const SizedBox(height: 20),
        Text(
          context.tr('تم الإرسال!', 'Sent!'),
          style: AppTypography.headlineSmall.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 12),
        Text(
          context.tr(
            'تم إرسال رابط استعادة كلمة المرور إلى:\n$email\n\nتحقق من بريدك الإلكتروني.',
            'A password reset link has been sent to:\n$email\n\nCheck your inbox.',
          ),
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium.copyWith(color: context.textSecondary),
        ),
        const SizedBox(height: 32),
        AppButton(
          label: context.tr('العودة لتسجيل الدخول', 'Back to Login'),
          onPressed: onBack,
        ),
      ],
    );
  }
}
