import '../../domain/entities/user_entity.dart';

class UserModel extends UserEntity {
  UserModel({
    required super.id,
    required super.email,
    super.phoneNumber,
    super.profilePictureUrl,
    required super.fullName,
    required super.createdAt,
    super.role,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'],
      email: json['email'],
      phoneNumber: json['phone_number'],
      profilePictureUrl: json['profile_picture_url'],
      fullName: json['full_name'] ?? '',
      createdAt: DateTime.parse(json['created_at']),
      role: json['role'] == 'admin' ? 'admin' : 'customer',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'phone_number': phoneNumber,
      'profile_picture_url': profilePictureUrl,
      'full_name': fullName,
      'created_at': createdAt.toIso8601String(),
      'role': role,
    };
  }
}
