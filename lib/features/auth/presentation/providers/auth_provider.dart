import 'package:flutter/material.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/entities/user_entity.dart';

class AuthProvider extends ChangeNotifier {
  final AuthRepository _authRepository;
  UserEntity? _user;
  bool _isLoading = false;
  String? _initializationError;

  AuthProvider(this._authRepository) {
    _checkCurrentUser();
  }

  UserEntity? get user => _user;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _user != null;
  String? get initializationError => _initializationError;

  Future<void> _checkCurrentUser() async {
    _isLoading = true;
    _initializationError = null;
    notifyListeners();
    try {
      _user = await _authRepository.getCurrentUser();
    } catch (error) {
      _user = null;
      _initializationError = error.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> retryCurrentUser() => _checkCurrentUser();

  void clearInitializationError() {
    if (_initializationError == null) return;
    _initializationError = null;
    notifyListeners();
  }

  Future<String?> signUp({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _authRepository.signUpWithEmail(
        email: email,
        password: password,
        fullName: fullName,
        phoneNumber: phoneNumber,
      );
      _isLoading = false;
      notifyListeners();
      return null;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return e.toString();
    }
  }

  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _authRepository.requestEmailOtp(email: email, password: password);
      _isLoading = false;
      notifyListeners();
      return null;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return e.toString();
    }
  }

  Future<String?> signInWithGoogle(String idToken) async {
    _isLoading = true;
    notifyListeners();
    try {
      _user = await _authRepository.signInWithGoogle(idToken);
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      _user = await _authRepository.verifyEmailOtp(email: email, code: code);
      _isLoading = false;
      notifyListeners();
      return null;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return e.toString();
    }
  }

  Future<String?> requestPasswordReset(String email) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _authRepository.requestPasswordReset(email);
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _authRepository.resetPassword(
        email: email,
        code: code,
        newPassword: newPassword,
      );
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _authRepository.signOut();
    _user = null;
    notifyListeners();
  }
}
