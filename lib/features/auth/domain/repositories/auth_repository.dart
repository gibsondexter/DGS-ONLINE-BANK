import '../entities/user_entity.dart';

abstract class AuthRepository {
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
  });

  Future<void> requestEmailOtp({
    required String email,
    required String password,
  });

  Future<UserEntity?> signInWithGoogle(String idToken);

  Future<void> requestPasswordReset(String email);

  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  });

  Future<UserEntity?> verifyEmailOtp({
    required String email,
    required String code,
  });

  Future<void> signOut();

  Future<UserEntity?> getCurrentUser();

  Future<void> updatePhoneNumber(String phoneNumber);
}
