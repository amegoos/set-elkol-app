import '../../../../core/domain/entities/vendor.dart';

class VendorModel extends Vendor {
  const VendorModel({
    required super.id,
    required super.name,
    required super.isActive,
    required super.offersDelivery,
    required super.offersPickup,
    required super.createdAt,
    super.logoUrl,
    super.coverUrl,
    super.description,
    super.governorate,
    super.area,
    super.rating,
    super.totalReviews,
    super.deliveryFee,
    super.minOrder,
    super.deliveryRadiusKm,
    super.avgPrepTimeMinutes,
    super.latitude,
    super.longitude,
    super.isVerified,
    super.isOpen = true,
    super.openTime,
    super.closeTime,
    super.updatedAt,
  });

  factory VendorModel.fromJson(Map<String, dynamic> json) {
    final hours = json['business_hours'] is Map
        ? Map<String, dynamic>.from(json['business_hours'] as Map)
        : null;
    return VendorModel(
      id: json['id']?.toString() ?? '',
      name: (json['shop_name'] ??
              json['business_name'] ??
              json['name'] ??
              'مطبخ ست الكل')
          .toString(),
      logoUrl: json['logo_url'] as String? ?? json['cover_image'] as String?,
      coverUrl: json['cover_url'] as String? ?? json['cover_image'] as String?,
      description: json['description'] as String? ?? json['bio'] as String?,
      governorate: json['governorate'] as String?,
      area: json['area'] as String?,
      rating: (json['rating_avg'] as num?)?.toDouble() ??
          (json['rating'] as num?)?.toDouble() ??
          0.0,
      totalReviews: (json['rating_count'] as num?)?.toInt() ??
          (json['total_reviews'] as num?)?.toInt() ??
          0,
      isActive: json['is_active'] as bool? ?? true,
      isOpen: json['is_open'] as bool? ?? true,
      offersDelivery: json['offers_delivery'] as bool? ??
          json['delivery_available'] as bool? ??
          true,
      offersPickup: json['offers_pickup'] as bool? ??
          json['pickup_available'] as bool? ??
          false,
      deliveryFee: (json['delivery_fee'] as num?)?.toDouble(),
      minOrder: json['min_order'] != null
          ? (json['min_order'] as num).toDouble()
          : (json['min_order_amount'] as num?)?.toDouble(),
      deliveryRadiusKm: (json['delivery_radius_km'] as num?)?.toDouble(),
      avgPrepTimeMinutes: (json['avg_prep_time_minutes'] as num?)?.toInt(),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      isVerified: json['is_verified'] as bool?,
      openTime: hours?['open']?.toString() ?? json['open_time']?.toString(),
      closeTime: hours?['close']?.toString() ?? json['close_time']?.toString(),
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'shop_name': name,
        'business_name': name,
        'logo_url': logoUrl,
        if (coverUrl != null) 'cover_url': coverUrl,
        'cover_image': coverUrl ?? logoUrl,
        'description': description,
        'bio': description,
        'governorate': governorate,
        'area': area,
        'rating_avg': rating,
        'rating_count': totalReviews,
        'is_active': isActive,
        'is_open': isOpen,
        'offers_delivery': offersDelivery,
        'delivery_available': offersDelivery,
        'offers_pickup': offersPickup,
        'pickup_available': offersPickup,
        'delivery_fee': deliveryFee,
        'min_order': minOrder,
        'min_order_amount': minOrder,
        'delivery_radius_km': deliveryRadiusKm,
        'avg_prep_time_minutes': avgPrepTimeMinutes,
        'latitude': latitude,
        'longitude': longitude,
        'is_verified': isVerified,
        if (openTime != null || closeTime != null)
          'business_hours': {
            'open': openTime ?? '09:00',
            'close': closeTime ?? '23:00',
          },
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt?.toIso8601String(),
      };
}
