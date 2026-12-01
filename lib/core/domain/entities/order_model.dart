class OrderModel {
  OrderModel({
    required this.id,
    required this.status,
    required this.totalAmount,
    required this.paymentMethod,
    required this.createdAt,
    this.vendorName,
    this.deliveryAddress,
    this.items = const [],
    this.orderNumber,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.vendorId,
    this.vendorIds = const [],
    this.subtotal = 0.0,
    this.deliveryFee = 0.0,
    this.discountAmount = 0.0,
    this.promoCode,
    this.paymentStatus = 'pending',
    this.paymentReference,
    this.deliveryType = 'delivery',
    this.notes,
    this.cancelReason,
    this.deliveryLat,
    this.deliveryLng,
    this.driverLat,
    this.driverLng,
    this.driverUpdatedAt,
    this.statusHistory = const [],
  });

  final String id;
  String status;
  final double totalAmount;
  final String paymentMethod;
  final DateTime createdAt;
  final String? vendorName;
  final String? deliveryAddress;
  final List<Map<String, dynamic>> items;

  final String? orderNumber;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String? vendorId;
  final List<String> vendorIds;
  final double subtotal;
  final double deliveryFee;
  final double discountAmount;
  final String? promoCode;
  final String paymentStatus;
  final String? paymentReference;
  final String deliveryType;
  final String? notes;
  final String? cancelReason;
  final double? deliveryLat;
  final double? deliveryLng;
  final double? driverLat;
  final double? driverLng;
  final DateTime? driverUpdatedAt;
  final List<Map<String, dynamic>> statusHistory;

  bool get hasLiveDriverLocation => driverLat != null && driverLng != null;

  static String? _formatAddress(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) return raw;
    if (raw is Map) {
      final parts = [
        raw['label']?.toString(),
        raw['governorate']?.toString(),
        raw['area']?.toString(),
        raw['street']?.toString() ?? raw['street_address']?.toString(),
      ].where((s) => s != null && s.trim().isNotEmpty).toList();
      return parts.isEmpty ? null : parts.join(' - ');
    }
    return raw.toString();
  }

  static List<Map<String, dynamic>> _parseMapList(dynamic raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (raw is Map) {
      return raw.values
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    final rawAddr = json['delivery_address'];
    double? dLat;
    double? dLng;
    if (rawAddr is Map) {
      dLat = (rawAddr['latitude'] as num?)?.toDouble();
      dLng = (rawAddr['longitude'] as num?)?.toDouble();
    }

    final driverLoc = json['driver_location'];
    double? drvLat;
    double? drvLng;
    DateTime? drvAt;
    if (driverLoc is Map) {
      drvLat = (driverLoc['latitude'] as num?)?.toDouble();
      drvLng = (driverLoc['longitude'] as num?)?.toDouble();
      if (driverLoc['updated_at'] is String) {
        drvAt = DateTime.tryParse(driverLoc['updated_at'] as String);
      }
    }

    final vIdsRaw = json['vendor_ids'];
    final parsedVendorIds = <String>[];
    if (vIdsRaw is Map) {
      for (final e in vIdsRaw.entries) {
        if (e.value == true) parsedVendorIds.add(e.key.toString());
      }
    } else if (vIdsRaw is List) {
      parsedVendorIds.addAll(vIdsRaw.map((e) => e.toString()));
    }

    final primaryVid = json['vendor_id'] as String?;
    if (primaryVid != null &&
        primaryVid.isNotEmpty &&
        !parsedVendorIds.contains(primaryVid)) {
      parsedVendorIds.add(primaryVid);
    }

    final itemsList = _parseMapList(json['items'] ?? json['order_items']);

    return OrderModel(
      id: json['id'] as String? ?? '',
      orderNumber: json['order_number'] as String?,
      status: json['order_status'] as String? ??
          json['status'] as String? ??
          'pending',
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ??
          (json['total_amount'] as num?)?.toDouble() ??
          0.0,
      deliveryFee: (json['delivery_fee'] as num?)?.toDouble() ?? 0.0,
      discountAmount: (json['discount_amount'] as num?)?.toDouble() ?? 0.0,
      promoCode: json['promo_code'] as String?,
      paymentMethod: json['payment_method'] as String? ?? 'cash_on_delivery',
      paymentStatus: json['payment_status'] as String? ?? 'pending',
      paymentReference: json['payment_reference'] as String?,
      deliveryType: json['delivery_type'] as String? ?? 'delivery',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String) ?? DateTime.now()
          : DateTime.now(),
      vendorName: (json['vendor_name'] as String?) ??
          (json['vendors'] is Map
              ? (json['vendors'] as Map)['name'] as String?
              : null),
      customerId: json['customer_id'] as String?,
      customerName: json['customer_name'] as String?,
      customerPhone: json['customer_phone'] as String?,
      vendorId: primaryVid,
      vendorIds: parsedVendorIds,
      deliveryAddress: _formatAddress(rawAddr),
      items: itemsList,
      notes: json['notes'] as String?,
      cancelReason: json['cancel_reason'] as String?,
      deliveryLat: dLat,
      deliveryLng: dLng,
      driverLat: drvLat,
      driverLng: drvLng,
      driverUpdatedAt: drvAt,
      statusHistory: _parseMapList(json['status_history']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (orderNumber != null) 'order_number': orderNumber,
      'order_status': status,
      'status': status,
      'subtotal': subtotal,
      'delivery_fee': deliveryFee,
      'discount_amount': discountAmount,
      'total_amount': totalAmount,
      if (promoCode != null) 'promo_code': promoCode,
      'payment_method': paymentMethod,
      'payment_status': paymentStatus,
      if (paymentReference != null) 'payment_reference': paymentReference,
      'delivery_type': deliveryType,
      if (customerId != null) 'customer_id': customerId,
      if (vendorId != null) 'vendor_id': vendorId,
      'created_at': createdAt.toIso8601String(),
      'delivery_address': deliveryAddress,
      'order_items': items,
      'items': items,
    };
  }
}
