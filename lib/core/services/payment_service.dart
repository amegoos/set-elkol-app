import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/firebase_providers.dart';

enum PaymentGatewayType {
  card,
  cash,
  instapay,
  vodafoneCash,
}

class PaymentResult {
  final bool success;
  final String? transactionId;
  final String? paymentStatus;
  final String? errorMessage;

  PaymentResult({
    required this.success,
    this.transactionId,
    this.paymentStatus,
    this.errorMessage,
  });
}

class PaymentService {
  final FirebaseDatabase _db;
  final fb_auth.FirebaseAuth _auth;

  PaymentService(this._db, this._auth);

  /// Records a client payment intent cleanly without self-verifying money on client.
  /// Authoritative verification happens exclusively via server webhook or Admin approval.
  Future<PaymentResult> processOrderPayment({
    required String orderId,
    required double amount,
    required PaymentGatewayType gateway,
    Map<String, dynamic>? paymentDetails,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return PaymentResult(
          success: false,
          errorMessage: 'المستخدم غير مسجل الدخول',
        );
      }

      final transactionId = 'TXN_${DateTime.now().millisecondsSinceEpoch}';
      final hasReference =
          (paymentDetails?['reference']?.toString().trim().isNotEmpty ?? false);
      final status = gateway == PaymentGatewayType.cash
          ? 'pending'
          : (hasReference ? 'awaiting_verification' : 'pending');

      await _db.ref('payment_transactions/$transactionId').set({
        'id': transactionId,
        'order_id': orderId,
        'user_id': user.uid,
        'amount': amount,
        'method': gateway.name,
        'gateway': gateway.name,
        'transaction_id': transactionId,
        'status': status,
        'created_at': DateTime.now().toIso8601String(),
        'payload': {
          'gateway_type': gateway.name,
          'details': paymentDetails ?? {},
          'processed_at': DateTime.now().toIso8601String(),
        },
      });

      await _db.ref('orders/$orderId').update({
        'payment_status': status,
        if (hasReference)
          'payment_reference': paymentDetails!['reference'].toString().trim(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      return PaymentResult(
        success: true,
        transactionId: transactionId,
        paymentStatus: status,
      );
    } catch (e) {
      return PaymentResult(
        success: false,
        errorMessage: 'فشل في تسجيل بيانات العملية: $e',
      );
    }
  }
}

final paymentServiceProvider = Provider<PaymentService>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  final auth = ref.watch(firebaseAuthProvider);
  return PaymentService(db, auth);
});
