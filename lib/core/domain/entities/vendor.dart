import 'package:equatable/equatable.dart';

/// Domain entity for a vendor/seller.
class Vendor extends Equatable {
  const Vendor({
    required this.id,
    required this.name,
    required this.isActive,
    required this.offersDelivery,
    required this.offersPickup,
    required this.createdAt,
    this.logoUrl,
    this.coverUrl,
    this.description,
    this.governorate,
    this.area,
    this.rating,
    this.totalReviews,
    this.deliveryFee,
    this.minOrder,
    this.deliveryRadiusKm,
    this.avgPrepTimeMinutes,
    this.latitude,
    this.longitude,
    this.isVerified,
    this.isOpen = true,
    this.openTime,
    this.closeTime,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? logoUrl;
  final String? coverUrl;
  final String? description;
  final String? governorate;
  final String? area;
  final double? rating;
  final int? totalReviews;
  final bool isActive;
  final bool isOpen;
  final bool offersDelivery;
  final bool offersPickup;
  final double? deliveryFee;
  final double? minOrder;
  final double? deliveryRadiusKm;
  final int? avgPrepTimeMinutes;
  final double? latitude;
  final double? longitude;
  final bool? isVerified;
  final String? openTime;
  final String? closeTime;
  final DateTime createdAt;
  final DateTime? updatedAt;

  Vendor copyWith({
    String? id,
    String? name,
    String? logoUrl,
    String? coverUrl,
    String? description,
    String? governorate,
    String? area,
    double? rating,
    int? totalReviews,
    bool? isActive,
    bool? isOpen,
    bool? offersDelivery,
    bool? offersPickup,
    double? deliveryFee,
    double? minOrder,
    double? deliveryRadiusKm,
    int? avgPrepTimeMinutes,
    double? latitude,
    double? longitude,
    bool? isVerified,
    String? openTime,
    String? closeTime,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Vendor(
      id: id ?? this.id,
      name: name ?? this.name,
      logoUrl: logoUrl ?? this.logoUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      description: description ?? this.description,
      governorate: governorate ?? this.governorate,
      area: area ?? this.area,
      rating: rating ?? this.rating,
      totalReviews: totalReviews ?? this.totalReviews,
      isActive: isActive ?? this.isActive,
      isOpen: isOpen ?? this.isOpen,
      offersDelivery: offersDelivery ?? this.offersDelivery,
      offersPickup: offersPickup ?? this.offersPickup,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      minOrder: minOrder ?? this.minOrder,
      deliveryRadiusKm: deliveryRadiusKm ?? this.deliveryRadiusKm,
      avgPrepTimeMinutes: avgPrepTimeMinutes ?? this.avgPrepTimeMinutes,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      isVerified: isVerified ?? this.isVerified,
      openTime: openTime ?? this.openTime,
      closeTime: closeTime ?? this.closeTime,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        logoUrl,
        coverUrl,
        description,
        governorate,
        area,
        rating,
        totalReviews,
        isActive,
        isOpen,
        offersDelivery,
        offersPickup,
        deliveryFee,
        minOrder,
        deliveryRadiusKm,
        avgPrepTimeMinutes,
        latitude,
        longitude,
        isVerified,
        openTime,
        closeTime,
        createdAt,
        updatedAt,
      ];
}
