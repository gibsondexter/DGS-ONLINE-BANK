import '../../../../core/api/api_client.dart';
import '../../domain/entities/user_entity.dart';
import '../../domain/repositories/auth_repository.dart';
import '../models/user_model.dart';

class AuthRepositoryImpl implements AuthRepository {
  final ApiClient _apiClient;

  AuthRepositoryImpl(this._apiClient);

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
  }) async {
    await _apiClient.post('/auth/signup', {
      'email': email,
      'password': password,
      'full_name': fullName,
      'phone_number': phoneNumber,
    });
  }

  @override
  Future<UserEntity?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final response = await _apiClient.post('/auth/login', {
      'email': email,
      'password': password,
    });
    return _saveSession(response);
  }

  @override
  Future<UserEntity?> signInWithGoogle(String idToken) async {
    final response = await _apiClient.post('/auth/google', {
      'id_token': idToken,
    });
    return _saveSession(response);
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    await _apiClient.post('/auth/forgot-password', {'email': email});
  }

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await _apiClient.post('/auth/reset-password', {
      'email': email,
      'code': code,
      'new_password': newPassword,
    });
  }

  @override
  Future<void> signOut() async {
    try {
      await _apiClient.post('/auth/logout', {});
    } finally {
      await _apiClient.clearAuthToken();
    }
  }

  @override
  Future<UserEntity?> getCurrentUser() async {
    final token = await _apiClient.readAuthToken();
    if (token == null) {
      return null;
    }

    final response = await _apiClient.get('/auth/me', token: token);
    final rawUser = response['user'];
    if (rawUser is Map) {
      return UserModel.fromJson(Map<String, dynamic>.from(rawUser));
    }
    throw const FormatException('The API returned an invalid user session.');
  }

  @override
  Future<void> updatePhoneNumber(String phoneNumber) async {
    await _apiClient.post('/auth/update-phone', {'phone_number': phoneNumber});
  }

  @override
  Future<UserEntity> updateProfilePicture(String? profilePictureUrl) async {
    final response = await _apiClient.post('/auth/update-profile-picture', {
      'profile_picture_url': profilePictureUrl,
    });
    final rawUser = response['user'];
    if (rawUser is! Map) {
      throw const FormatException('The API returned an invalid user profile.');
    }
    return UserModel.fromJson(Map<String, dynamic>.from(rawUser));
  }

  Future<UserEntity> _saveSession(Map<String, dynamic> response) async {
    final rawUser = response['user'];
    final token = response['token'];
    if (rawUser is! Map || token is! String || token.isEmpty) {
      throw const FormatException(
        'The API returned an invalid authentication response.',
      );
    }

    final user = UserModel.fromJson(Map<String, dynamic>.from(rawUser));
    await _apiClient.saveAuthToken(token);
    return user;
  }
}
