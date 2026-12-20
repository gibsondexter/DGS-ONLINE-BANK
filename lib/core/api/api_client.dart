import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../constants/constants.dart';

class ApiClient {
  static const String _tokenStorageKey = 'render_api_access_token';
  static const Duration _requestTimeout = Duration(seconds: 15);
  final FlutterSecureStorage _secureStorage;
  String get baseUrl => AppConstants.apiBaseUrl;

  ApiClient({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  Future<void> saveAuthToken(String token) {
    return _secureStorage
        .write(key: _tokenStorageKey, value: token)
        .timeout(_requestTimeout);
  }

  Future<String?> readAuthToken() {
    return _secureStorage.read(key: _tokenStorageKey).timeout(_requestTimeout);
  }

  Future<void> clearAuthToken() {
    return _secureStorage
        .delete(key: _tokenStorageKey)
        .timeout(_requestTimeout);
  }

  Future<Map<String, dynamic>> get(String endpoint, {String? token}) async {
    final authToken = token ?? await readAuthToken();
    return _sendRequest(
      () => http
          .get(
            Uri.parse('$baseUrl$endpoint'),
            headers: {
              'Content-Type': 'application/json',
              if (authToken != null) 'Authorization': 'Bearer $authToken',
            },
          )
          .timeout(_requestTimeout),
    );
  }

  Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    final authToken = token ?? await readAuthToken();
    return _sendRequest(
      () => http
          .post(
            Uri.parse('$baseUrl$endpoint'),
            headers: {
              'Content-Type': 'application/json',
              if (authToken != null) 'Authorization': 'Bearer $authToken',
            },
            body: jsonEncode(body),
          )
          .timeout(_requestTimeout),
    );
  }

  Future<Map<String, dynamic>> _sendRequest(
    Future<http.Response> Function() send,
  ) async {
    try {
      return _handleResponse(await send());
    } on http.ClientException {
      throw Exception(
        'Cannot reach the DGS API at $baseUrl. Start the backend and check its CORS_ORIGINS setting.',
      );
    } on TimeoutException {
      throw Exception(
        'The DGS API at $baseUrl did not respond in time. Check the backend connection.',
      );
    }
  }

  Map<String, dynamic> _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body);
    } else {
      throw Exception('API Error: ${response.statusCode} - ${response.body}');
    }
  }
}
