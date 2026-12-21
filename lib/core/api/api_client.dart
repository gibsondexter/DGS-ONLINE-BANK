import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../constants/constants.dart';

class ApiClient {
  static const String _tokenStorageKey = 'render_api_access_token';

  // Allow Render enough time to wake up and respond.
  static const Duration _requestTimeout = Duration(seconds: 120);

  final FlutterSecureStorage _secureStorage;

  String get baseUrl => AppConstants.apiBaseUrl;

  ApiClient({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  // Save authentication token.
  Future<void> saveAuthToken(String token) {
    return _secureStorage
        .write(key: _tokenStorageKey, value: token)
        .timeout(_requestTimeout);
  }

  // Read authentication token.
  Future<String?> readAuthToken() {
    return _secureStorage.read(key: _tokenStorageKey).timeout(_requestTimeout);
  }

  // Clear authentication token.
  Future<void> clearAuthToken() {
    return _secureStorage
        .delete(key: _tokenStorageKey)
        .timeout(_requestTimeout);
  }

  // GET request.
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

  // POST request.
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

  // Handle API requests and errors.
  Future<Map<String, dynamic>> _sendRequest(
    Future<http.Response> Function() send,
  ) async {
    try {
      final response = await send();
      return _handleResponse(response);
    } on TimeoutException {
      throw Exception(
        'The DGS Online Bank server is taking too long to respond. '
        'Please check your internet connection and try again.',
      );
    } on http.ClientException {
      throw Exception(
        'Unable to connect to the DGS Online Bank server. '
        'Please check your internet connection.',
      );
    } on FormatException {
      throw Exception(
        'The server returned an invalid response. Please try again later.',
      );
    }
  }

  // Process server responses.
  Map<String, dynamic> _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decodedResponse = jsonDecode(response.body);

      if (decodedResponse is Map<String, dynamic>) {
        return decodedResponse;
      }

      throw Exception('Unexpected response format from the server.');
    }

    throw Exception('API Error: ${response.statusCode} - ${response.body}');
  }
}
