import 'package:equatable/equatable.dart';
import 'vendor.dart';
import 'category.dart';

class Product extends Equatable {
  const Product({
    required this.id,
    required this.vendorId,
    required this.categoryId,
    required this.name,
    required this.price,
    required this.isAvailable,
    required this.isFeatured,
    required this.isVegetarian,
    required this.isSpicy,
    required this.additionalImages,
    required this.createdAt,
    required this.updatedAt,
    this.nameEn,
    this.description,
    this.ingredients,
    this.allergens,
    this.servingSize,
    this.discountPrice,
    this.rating,
    this.totalReviews,
    this.imageUrl,
    this.availableQuantity,
    this.preparationTimeMinutes,
    this.vendor,
    this.category,
    this.isDeleted = false,
  });

  final String id;
  final String vendorId;
  final String categoryId;
  final String name;
  final String? nameEn;
  final String? description;
  final String? ingredients;
  final String? allergens;
  final String? servingSize;
  final double price;
  final double? discountPrice;
  final double? rating;
  final int? totalReviews;
  final String? imageUrl;
  final List<String> additionalImages;
  final int? availableQuantity;
  final int? preparationTimeMinutes;
  final bool isAvailable;
  final bool isFeatured;
  final bool isVegetarian;
  final bool isSpicy;
  final bool isDeleted;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Vendor? vendor;
  final Category? category;

  double get effectivePrice =>
      (discountPrice != null && discountPrice! > 0 && discountPrice! < price)
          ? discountPrice!
          : price;

  bool get inStock =>
      !isDeleted &&
      isAvailable &&
      (availableQuantity == null || (availableQuantity ?? 0) > 0);
  String get vendorName => vendor?.name ?? 'مطبخ ست الكل';

  Product copyWith({
    String? id,
    String? vendorId,
    String? categoryId,
    String? name,
    String? nameEn,
    String? description,
    String? ingredients,
    String? allergens,
    String? servingSize,
    double? price,
    double? discountPrice,
    double? rating,
    int? totalReviews,
    String? imageUrl,
    List<String>? additionalImages,
    int? availableQuantity,
    int? preparationTimeMinutes,
    bool? isAvailable,
    bool? isFeatured,
    bool? isVegetarian,
    bool? isSpicy,
    bool? isDeleted,
    DateTime? createdAt,
    DateTime? updatedAt,
    Vendor? vendor,
    Category? category,
  }) {
    return Product(
      id: id ?? this.id,
      vendorId: vendorId ?? this.vendorId,
      categoryId: categoryId ?? this.categoryId,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      description: description ?? this.description,
      ingredients: ingredients ?? this.ingredients,
      allergens: allergens ?? this.allergens,
      servingSize: servingSize ?? this.servingSize,
      price: price ?? this.price,
      discountPrice: discountPrice ?? this.discountPrice,
      rating: rating ?? this.rating,
      totalReviews: totalReviews ?? this.totalReviews,
      imageUrl: imageUrl ?? this.imageUrl,
      additionalImages: additionalImages ?? this.additionalImages,
      availableQuantity: availableQuantity ?? this.availableQuantity,
      preparationTimeMinutes:
          preparationTimeMinutes ?? this.preparationTimeMinutes,
      isAvailable: isAvailable ?? this.isAvailable,
      isFeatured: isFeatured ?? this.isFeatured,
      isVegetarian: isVegetarian ?? this.isVegetarian,
      isSpicy: isSpicy ?? this.isSpicy,
      isDeleted: isDeleted ?? this.isDeleted,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      vendor: vendor ?? this.vendor,
      category: category ?? this.category,
    );
  }

  @override
  List<Object?> get props => [
        id,
        vendorId,
        categoryId,
        name,
        nameEn,
        description,
        ingredients,
        allergens,
        servingSize,
        price,
        discountPrice,
        rating,
        totalReviews,
        imageUrl,
        additionalImages,
        availableQuantity,
        preparationTimeMinutes,
        isAvailable,
        isFeatured,
        isVegetarian,
        isSpicy,
        isDeleted,
        createdAt,
        updatedAt,
        vendor,
        category,
      ];
}
