import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/domain/entities/address.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/app_settings_service.dart';
import '../../../../core/services/payment_service.dart';
import '../../../../core/services/promo_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/address_providers.dart';
import '../providers/customer_providers.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  String _deliveryType = 'delivery'; // 'delivery' | 'pickup'
  String _paymentMethod = 'cash_on_delivery'; // 'cash_on_delivery' | 'instapay' | 'vodafone_cash'
  final _promoCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  bool _applyingPromo = false;
  bool _placingOrder = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(currentProfileProvider);
    _phoneCtrl.text = profile?.phone ?? '';
  }

  @override
  void dispose() {
    _promoCtrl.dispose();
    _notesCtrl.dispose();
    _refCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyPromo(CartState cart) async {
    final code = _promoCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    final userId = ref.read(firebaseAuthProvider).currentUser?.uid ?? '';

    setState(() => _applyingPromo = true);
    try {
      final res = await ref.read(promoServiceProvider).validatePromoCode(
            code: code,
            subtotal: cart.subtotal,
            vendorId: cart.vendorId ?? '',
            userId: userId,
            deliveryFee:
                _deliveryType == 'pickup' ? 0.0 : cart.estimatedDeliveryFee,
          );
      if (!mounted) return;
      if (res.isValid && res.promo != null) {
        ref.read(cartProvider.notifier).applyPromo(
              promo: res.promo!,
              discount: res.discountAmount,
              isFreeDelivery: res.isFreeDelivery,
            );
        context.showSnack(context.tr(
          'تم تطبيق الخصم (${res.discountAmount.toStringAsFixed(0)} ج.م) ✓',
          'Promo applied (${res.discountAmount.toStringAsFixed(0)} EGP off) ✓',
        ));
      } else {
        context.showSnack(
          res.errorMessage ?? context.tr('كود غير صالح', 'Invalid promo code'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _applyingPromo = false);
    }
  }

  Future<void> _placeOrder(CartState cart, Address? selectedAddress) async {
    final user =
        ref.read(authProvider).user ?? ref.read(firebaseAuthProvider).currentUser;
    final profile = ref.read(currentProfileProvider);
    if (user == null || profile == null) {
      context.showSnack(
        context.tr('يرجى تسجيل الدخول لإتمام الطلب', 'Please sign in first'),
        isError: true,
      );
      context.push(RouteNames.login);
      return;
    }

    if (cart.isEmpty) return;

    final primaryVid = cart.vendorId?.trim() ?? '';
    final hasInvalidVendor = primaryVid.isEmpty ||
        cart.vendorIds.isEmpty ||
        (!AppConfig.enableDemoAuth &&
            cart.vendorIds.any((id) =>
                id == '00000000-0000-0000-0000-000000000001' ||
                id.startsWith('demo-')));
    if (hasInvalidVendor && !kDebugMode) {
      context.showSnack(
        context.tr(
          'عذراً، هذا الصنف تجريبي ولا يرتبط بمطبخ نشط حالياً. يرجى اختيار وجبة من مطبخ مسجل.',
          'This dish is a sample item without an active kitchen. Please select a live kitchen meal.',
        ),
        isError: true,
      );
      return;
    }

    if (_deliveryType == 'delivery' && selectedAddress == null) {
      context.showSnack(
        context.tr(
          'يرجى إضافة أو اختيار عنوان للتوصيل',
          'Please select or add a delivery address',
        ),
        isError: true,
      );
      return;
    }

    if (_paymentMethod != 'cash_on_delivery' &&
        _refCtrl.text.trim().isEmpty) {
      context.showSnack(
        context.tr(
          'يرجى إدخال رقم مرجع التحويل للمراجعة',
          'Please enter the transfer reference number',
        ),
        isError: true,
      );
      return;
    }

    setState(() => _placingOrder = true);
    final db = ref.read(firebaseDatabaseProvider);

    try {
      // Pre-flight verification against live RTDB inventory (prevents deleted/unavailable checkout)
      for (final item in cart.items.values) {
        final snap = await db.ref('products/${item.product.id}').get();
        if (snap.exists && snap.value is Map) {
          final live = Map<String, dynamic>.from(snap.value as Map);
          if (live['is_deleted'] == true || live['is_available'] == false) {
            if (!mounted) return;
            context.showSnack(
              context.tr(
                'الوجبة "${item.product.name}" لم تعد متاحة، يرجى إزالتها من السلة',
                '"${item.product.name}" is no longer available.',
              ),
              isError: true,
            );
            setState(() => _placingOrder = false);
            return;
          }
          final stock = (live['stock_quantity'] ?? live['available_quantity']) as num?;
          if (stock != null && stock < item.quantity) {
            if (!mounted) return;
            context.showSnack(
              context.tr(
                'الكمية المطلوبة من "${item.product.name}" غير متوفرة حالياً',
                'Insufficient stock for "${item.product.name}".',
              ),
              isError: true,
            );
            setState(() => _placingOrder = false);
            return;
          }
        }
      }

      String? createdOrderId;
      final addressPayload = selectedAddress == null
          ? null
          : {
              'label': selectedAddress.label,
              'governorate': selectedAddress.governorate,
              'area': selectedAddress.area,
              'street': selectedAddress.streetAddress,
              if (selectedAddress.latitude != null)
                'latitude': selectedAddress.latitude,
              if (selectedAddress.longitude != null)
                'longitude': selectedAddress.longitude,
            };

      // Primary path: authoritative Firebase Cloud Function `createOrder`
      try {
        final fn = ref.read(firebaseFunctionsProvider);
        final callable = fn.httpsCallable('createOrder');
        final res = await callable.call({
          'items': cart.items.values
              .map((i) => {
                    'product_id': i.product.id,
                    'quantity': i.quantity,
                  })
              .toList(),
          'delivery_type': _deliveryType,
          'delivery_address': addressPayload,
          'payment_method': _paymentMethod,
          if (_refCtrl.text.trim().isNotEmpty)
            'payment_reference': _refCtrl.text.trim(),
          if (cart.appliedPromo != null) 'promo_code': cart.appliedPromo!.code,
          'customer_name': profile.name,
          'customer_phone': _phoneCtrl.text.trim(),
          if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
        }).timeout(const Duration(seconds: 8));

        if (res.data is Map && res.data['id'] != null) {
          createdOrderId = res.data['id'].toString();
        }
      } on FirebaseFunctionsException catch (e) {
        final msgLower = (e.message ?? '').toLowerCase();
        final isBusinessRejection = e.code == 'permission-denied' ||
            e.code == 'failed-precondition' ||
            e.code == 'invalid-argument' ||
            (e.code == 'not-found' &&
                (msgLower.contains('product') || msgLower.contains('promo')));
        if (isBusinessRejection) {
          throw Exception(e.message ?? e.code);
        }
        debugPrint('[Checkout] Cloud Function createOrder fallback note: $e');
      } catch (e) {
        debugPrint('[Checkout] Cloud Function createOrder fallback note: $e');
      }

      // Guarded RTDB fallback when Functions haven't been deployed yet
      if (createdOrderId == null) {
        if (primaryVid.isEmpty || cart.vendorIds.isEmpty) {
          throw Exception(
            mounted
                ? context.tr(
                    'بيانات المطبخ غير مكتملة لهذا الطلب',
                    'Vendor information is missing for this order',
                  )
                : 'Vendor information is missing for this order',
          );
        }
        final orderRef = db.ref('orders').push();
        createdOrderId = orderRef.key!;
        final deliveryFee =
            _deliveryType == 'pickup' ? 0.0 : cart.estimatedDeliveryFee;
        final total =
            (cart.subtotal - cart.promoDiscount + deliveryFee).clamp(1.0, double.infinity);
        final nowIso = DateTime.now().toIso8601String();
        final vendorIdsMap = {for (final vid in cart.vendorIds) vid: true};
        final primaryVendorId = primaryVid;

        final initialPaymentStatus = _paymentMethod == 'cash_on_delivery'
            ? 'pending'
            : 'awaiting_verification';

        await orderRef.set({
          'id': createdOrderId,
          'order_number':
              'SK-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
          'customer_id': user.uid,
          'customer_name': profile.name,
          'customer_phone': _phoneCtrl.text.trim(),
          'vendor_id': primaryVendorId,
          'vendor_name': cart.vendor?.name ?? 'مطبخ ست الكل',
          'vendor_ids': vendorIdsMap,
          'items': cart.items.values
              .map((i) => {
                    'product_id': i.product.id,
                    'product_name': i.product.name,
                    'vendor_id': i.product.vendorId,
                    'unit_price': i.product.effectivePrice,
                    'quantity': i.quantity,
                    'total_price': i.product.effectivePrice * i.quantity,
                  })
              .toList(),
          'subtotal': cart.subtotal,
          'delivery_fee': deliveryFee,
          'discount_amount': cart.promoDiscount,
          'total_amount': total,
          if (cart.appliedPromo != null) 'promo_code': cart.appliedPromo!.code,
          'delivery_type': _deliveryType,
          if (addressPayload != null) 'delivery_address': addressPayload,
          if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
          'payment_method': _paymentMethod,
          if (_refCtrl.text.trim().isNotEmpty)
            'payment_reference': _refCtrl.text.trim(),
          'payment_status': initialPaymentStatus,
          'status': 'pending',
          'order_status': 'pending',
          'created_at': nowIso,
          'updated_at': nowIso,
        });

        // Write multi-vendor index pointers allowed by RTDB rules
        for (final vid in cart.vendorIds) {
          await db.ref('vendor_orders/$vid/$createdOrderId').set({
            'order_id': createdOrderId,
            'created_at': nowIso,
          });
        }

        final gateway = _paymentMethod == 'instapay'
            ? PaymentGatewayType.instapay
            : (_paymentMethod == 'vodafone_cash'
                ? PaymentGatewayType.vodafoneCash
                : PaymentGatewayType.cash);

        await ref.read(paymentServiceProvider).processOrderPayment(
              orderId: createdOrderId,
              amount: total,
              gateway: gateway,
              paymentDetails: {
                if (_refCtrl.text.trim().isNotEmpty)
                  'reference': _refCtrl.text.trim(),
              },
            );
      }

      ref.read(cartProvider.notifier).clear();
      if (!mounted) return;
      context.showSnack(
        context.tr('تم إرسال طلبك للمطبخ بنجاح! 🎉', 'Order placed! 🎉'),
      );
      context.go('/cart/order-confirm/$createdOrderId');
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر إتمام الطلب: $e', 'Checkout failed: $e'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _placingOrder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final addresses = ref.watch(userAddressesProvider).asData?.value ?? const [];
    final selectedAddress = ref.watch(activeDeliveryAddressProvider);
    final settingsAsync = ref.watch(appSettingsProvider);
    final instapayEnabled =
        settingsAsync.asData?.value['instapay_enabled'] != false;
    final vodafoneEnabled =
        settingsAsync.asData?.value['vodafone_cash_enabled'] != false;

    final deliveryFee =
        _deliveryType == 'pickup' ? 0.0 : cart.estimatedDeliveryFee;
    final grandTotal =
        (cart.subtotal - cart.promoDiscount + deliveryFee).clamp(0.0, double.infinity);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(title: Text(context.tr('إتمام الطلب', 'Checkout'))),
      body: cart.isEmpty
          ? Center(
              child: Text(
                context.tr('السلة فارغة', 'Cart is empty'),
                style: AppTypography.bodyLarge
                    .copyWith(color: context.textSecondary),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Fulfillment type
                  Text(
                    context.tr('طريقة الاستلام', 'Delivery Option'),
                    style: AppTypography.titleSmall
                        .copyWith(color: context.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _ChoiceBox(
                          icon: Icons.delivery_dining_rounded,
                          label: context.tr('توصيل للعنوان', 'Delivery'),
                          selected: _deliveryType == 'delivery',
                          onTap: () => setState(() => _deliveryType = 'delivery'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ChoiceBox(
                          icon: Icons.storefront_rounded,
                          label: context.tr('استلام من المطبخ', 'Pickup'),
                          selected: _deliveryType == 'pickup',
                          onTap: () => setState(() => _deliveryType = 'pickup'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Delivery Address Selection
                  if (_deliveryType == 'delivery') ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            context.tr('عنوان التوصيل', 'Delivery Address'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleSmall
                                .copyWith(color: context.textPrimary),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () => context.push(RouteNames.addAddress),
                          icon: const Icon(Icons.add_location_alt_outlined,
                              size: 16),
                          label: Text(context.tr('عنوان جديد', 'New Address')),
                        ),
                      ],
                    ),
                    if (addresses.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.12),
                          borderRadius: AppRadius.card,
                          border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.location_off_outlined,
                                color: AppColors.warning),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                context.tr(
                                  'لم تقومي بحفظ عنوان بعد. أضيفي عنوانك على الخريطة للمتابعة.',
                                  'No saved addresses yet. Add your address on the map to continue.',
                                ),
                                style: AppTypography.bodySmall
                                    .copyWith(color: context.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ...addresses.map((a) {
                        final isSelected = selectedAddress?.id == a.id;
                        return GestureDetector(
                          onTap: () => ref
                              .read(selectedAddressIdProvider.notifier)
                              .state = a.id,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: context.cardBg,
                              borderRadius: AppRadius.medium,
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primary
                                    : context.borderCol,
                                width: isSelected ? 1.8 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  color: isSelected
                                      ? AppColors.primary
                                      : context.textMuted,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        a.label,
                                        style: AppTypography.titleSmall.copyWith(
                                            color: context.textPrimary),
                                      ),
                                      Text(
                                        a.shortDisplay,
                                        style: AppTypography.bodySmall.copyWith(
                                            color: context.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 16),
                  ],

                  // Phone & Notes
                  AppTextField(
                    controller: _phoneCtrl,
                    label: context.tr('رقم للتواصل عند التوصيل', 'Contact Phone'),
                    hint: '01012345678',
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _notesCtrl,
                    label: context.tr('ملاحظات للمطبخ (اختياري)', 'Kitchen Notes'),
                    hint: context.tr('بدون شطة، موعد التوصيل...', 'Optional'),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 18),

                  // Promo Code Box
                  Text(
                    context.tr('كود الخصم', 'Promo Code'),
                    style: AppTypography.titleSmall
                        .copyWith(color: context.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _promoCtrl,
                          style: TextStyle(color: context.textPrimary),
                          decoration: InputDecoration(
                            hintText: context.tr('مثال: WELCOME10', 'e.g. WELCOME10'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton(
                        onPressed:
                            _applyingPromo ? null : () => _applyPromo(cart),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(90, 50),
                        ),
                        child: Text(_applyingPromo
                            ? '...'
                            : context.tr('تطبيق', 'Apply')),
                      ),
                    ],
                  ),
                  if (cart.appliedPromo != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.check_circle,
                            size: 16, color: AppColors.success),
                        const SizedBox(width: 6),
                        Text(
                          '${cart.appliedPromo!.code} (-${cart.promoDiscount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')})',
                          style: AppTypography.bodySmall
                              .copyWith(color: AppColors.success),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () =>
                              ref.read(cartProvider.notifier).removePromo(),
                          child: Text(context.tr('إزالة', 'Remove')),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 18),

                  // Payment Methods
                  Text(
                    context.tr('طريقة الدفع', 'Payment Method'),
                    style: AppTypography.titleSmall
                        .copyWith(color: context.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  _PaymentOption(
                    value: 'cash_on_delivery',
                    groupValue: _paymentMethod,
                    title: context.tr('الدفع نقداً عند الاستلام', 'Cash on Delivery'),
                    icon: Icons.payments_outlined,
                    onChanged: (v) => setState(() => _paymentMethod = v),
                  ),
                  if (instapayEnabled)
                    _PaymentOption(
                      value: 'instapay',
                      groupValue: _paymentMethod,
                      title: context.tr('تحويل إنستاباي (InstaPay)', 'InstaPay'),
                      icon: Icons.account_balance_outlined,
                      onChanged: (v) => setState(() => _paymentMethod = v),
                    ),
                  if (vodafoneEnabled)
                    _PaymentOption(
                      value: 'vodafone_cash',
                      groupValue: _paymentMethod,
                      title: context.tr('فودافون كاش', 'Vodafone Cash'),
                      icon: Icons.phone_android_outlined,
                      onChanged: (v) => setState(() => _paymentMethod = v),
                    ),

                  if (_paymentMethod != 'cash_on_delivery') ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: AppRadius.medium,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr(
                              'سيتم مراجعة مرجع التحويل وتأكيد الدفع عبر الإدارة قبل التسليم.',
                              'Transfer reference will be verified by Administration.',
                            ),
                            style: AppTypography.bodySmall
                                .copyWith(color: context.textPrimary),
                          ),
                          const SizedBox(height: 8),
                          AppTextField(
                            controller: _refCtrl,
                            label: context.tr(
                              'رقم مرجع العملية / الموبايل المحوِّل',
                              'Transaction Reference',
                            ),
                            hint: 'IP-123456',
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Summary Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Column(
                      children: [
                        _SumRow(
                          label: context.tr('المجموع الفرعي', 'Subtotal'),
                          val:
                              '${cart.subtotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                        ),
                        _SumRow(
                          label: context.tr('التوصيل', 'Delivery Fee'),
                          val:
                              '${deliveryFee.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                        ),
                        if (cart.promoDiscount > 0)
                          _SumRow(
                            label: context.tr('الخصم', 'Discount'),
                            val:
                                '-${cart.promoDiscount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                            valColor: AppColors.success,
                          ),
                        const Divider(height: 18),
                        _SumRow(
                          label: context.tr('الإجمالي المستحق', 'Total'),
                          val:
                              '${grandTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                          bold: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  AppButton(
                    label: context.tr('تأكيد وإرسال الطلب', 'Place Order'),
                    isLoading: _placingOrder,
                    onPressed: () => _placeOrder(cart, selectedAddress),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}

class _ChoiceBox extends StatelessWidget {
  const _ChoiceBox({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: AppRadius.card,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.12)
              : context.cardBg,
          borderRadius: AppRadius.card,
          border: Border.all(
            color: selected ? AppColors.primary : context.borderCol,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, color: selected ? AppColors.primary : context.textSecondary),
            const SizedBox(height: 4),
            Text(
              label,
              style: AppTypography.labelMedium.copyWith(
                color: selected ? AppColors.primary : context.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentOption extends StatelessWidget {
  const _PaymentOption({
    required this.value,
    required this.groupValue,
    required this.title,
    required this.icon,
    required this.onChanged,
  });

  final String value;
  final String groupValue;
  final String title;
  final IconData icon;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = value == groupValue;
    return GestureDetector(
      onTap: () => onChanged(value),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: AppRadius.medium,
          border: Border.all(
            color: selected ? AppColors.primary : context.borderCol,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? AppColors.primary : context.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: AppTypography.bodyMedium.copyWith(color: context.textPrimary),
              ),
            ),
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: selected ? AppColors.primary : context.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow({
    required this.label,
    required this.val,
    this.bold = false,
    this.valColor,
  });

  final String label;
  final String val;
  final bool bold;
  final Color? valColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (bold ? AppTypography.titleSmall : AppTypography.bodySmall)
                  .copyWith(color: bold ? context.textPrimary : context.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            val,
            style: (bold ? AppTypography.priceTag : AppTypography.bodySmall).copyWith(
              color: valColor ?? (bold ? AppColors.primary : context.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
