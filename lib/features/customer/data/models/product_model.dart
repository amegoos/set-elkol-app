import '../../../../core/domain/entities/product.dart';

class ProductModel extends Product {
  const ProductModel({
    required super.id,
    required super.vendorId,
    required super.categoryId,
    required super.name,
    required super.price,
    required super.isAvailable,
    required super.isFeatured,
    required super.isVegetarian,
    required super.isSpicy,
    required super.additionalImages,
    required super.createdAt,
    required super.updatedAt,
    super.nameEn,
    super.description,
    super.ingredients,
    super.allergens,
    super.servingSize,
    super.discountPrice,
    super.rating,
    super.totalReviews,
    super.imageUrl,
    super.availableQuantity,
    super.preparationTimeMinutes,
    super.vendor,
    super.category,
    super.isDeleted = false,
  });

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    final stockVal = json['stock_quantity'] ?? json['available_quantity'];
    return ProductModel(
      id: json['id']?.toString() ?? '',
      vendorId: json['vendor_id']?.toString() ??
          '00000000-0000-0000-0000-000000000001',
      categoryId: json['category_id']?.toString() ?? 'cat-1',
      name: json['name'] as String? ?? '',
      nameEn: json['name_en'] as String?,
      description: json['description'] as String?,
      ingredients: json['ingredients'] as String?,
      allergens: json['allergens'] as String?,
      servingSize: json['serving_size'] as String?,
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      discountPrice: (json['discount_price'] as num?)?.toDouble(),
      rating: (json['rating'] as num?)?.toDouble(),
      totalReviews: (json['total_reviews'] as num?)?.toInt(),
      imageUrl: json['image_url'] as String?,
      additionalImages: (json['additional_images'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      availableQuantity: (stockVal as num?)?.toInt(),
      preparationTimeMinutes:
          ((json['prep_time_minutes'] ?? json['preparation_time_minutes']) as num?)
              ?.toInt(),
      isAvailable: json['is_available'] as bool? ?? true,
      isFeatured: json['is_featured'] as bool? ?? false,
      isVegetarian: json['is_vegetarian'] as bool? ?? false,
      isSpicy: json['is_spicy'] as bool? ?? false,
      isDeleted: json['is_deleted'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? (DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'vendor_id': vendorId,
        'category_id': categoryId,
        'name': name,
        if (nameEn != null) 'name_en': nameEn,
        'description': description,
        if (ingredients != null) 'ingredients': ingredients,
        if (allergens != null) 'allergens': allergens,
        if (servingSize != null) 'serving_size': servingSize,
        'price': price,
        if (discountPrice != null) 'discount_price': discountPrice,
        'image_url': imageUrl,
        'additional_images': additionalImages,
        'available_quantity': availableQuantity,
        if (availableQuantity != null) 'stock_quantity': availableQuantity,
        'preparation_time_minutes': preparationTimeMinutes,
        if (preparationTimeMinutes != null)
          'prep_time_minutes': preparationTimeMinutes,
        'is_available': isAvailable,
        'is_featured': isFeatured,
        'is_vegetarian': isVegetarian,
        'is_spicy': isSpicy,
        'is_deleted': isDeleted,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}
