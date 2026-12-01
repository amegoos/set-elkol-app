import 'package:equatable/equatable.dart';

enum UserRole { customer, vendor, admin }

class UserProfile extends Equatable {
  const UserProfile({
    required this.id,
    required this.name,
    required this.role,
    required this.createdAt,
    required this.updatedAt,
    this.phone,
    this.email,
    this.profileImage,
    this.governorate,
    this.area,
    this.isSuspended = false,
  });

  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? profileImage;
  final String? governorate;
  final String? area;
  final bool isSuspended;
  final UserRole role;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isCustomer => role == UserRole.customer;
  bool get isVendor => role == UserRole.vendor;
  bool get isAdmin => role == UserRole.admin;

  UserProfile copyWith({
    String? id,
    String? name,
    String? phone,
    String? email,
    String? profileImage,
    String? governorate,
    String? area,
    bool? isSuspended,
    UserRole? role,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      profileImage: profileImage ?? this.profileImage,
      governorate: governorate ?? this.governorate,
      area: area ?? this.area,
      isSuspended: isSuspended ?? this.isSuspended,
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        phone,
        email,
        profileImage,
        governorate,
        area,
        isSuspended,
        role,
        createdAt,
        updatedAt,
      ];
}
