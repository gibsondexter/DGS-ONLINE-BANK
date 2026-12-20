class UserEntity {
  final String id;
  final String email;
  final String? phoneNumber;
  final String fullName;
  final DateTime createdAt;
  final String role;

  UserEntity({
    required this.id,
    required this.email,
    this.phoneNumber,
    required this.fullName,
    required this.createdAt,
    this.role = 'customer',
  });
}
