import 'package:dgs_online_bank/core/constants/constants.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses localhost and appends the API path for Chrome', () {
    expect(
      AppConstants.resolveApiBaseUrl(
        configuredUrl: 'http://10.0.2.2:3000/',
        isWeb: true,
      ),
      'http://localhost:3000/api',
    );
  });

  test('keeps emulator host and existing API path on Android', () {
    expect(
      AppConstants.resolveApiBaseUrl(
        configuredUrl: 'http://10.0.2.2:3000/api/',
        isWeb: false,
      ),
      'http://10.0.2.2:3000/api',
    );
  });

  test('preserves a configured non-local API host', () {
    expect(
      AppConstants.resolveApiBaseUrl(
        configuredUrl: 'https://api.example.com/banking/',
        isWeb: true,
      ),
      'https://api.example.com/banking/api',
    );
  });
}
