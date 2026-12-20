import 'package:flutter/foundation.dart';

class AppConstants {
  static const String supabaseUrl = 'https://qqztcgkjbtnstkvtkbvu.supabase.co';
  static const String supabaseAnonKey =
      'sb_publishable_jBJUWvgRS6m29BOgkcw4Gw_1GfBkDzF';
  static const String renderApiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String googleClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue:
        '908481690211-njn7e50tblb6f98l1dhr9eulrpcsqvbp.apps.googleusercontent.com',
  );

  static String get apiBaseUrl {
    final configuredUrl = renderApiBaseUrl.trim();
    const defaultUrl = 'https://dgs-online-bank.onrender.com/api';
    return resolveApiBaseUrl(
      configuredUrl: configuredUrl.isEmpty ? defaultUrl : configuredUrl,
      isWeb: kIsWeb,
    );
  }

  @visibleForTesting
  static String resolveApiBaseUrl({
    required String configuredUrl,
    required bool isWeb,
  }) {
    final uri = Uri.parse(configuredUrl);
    final host = isWeb && uri.host == '10.0.2.2' ? 'localhost' : uri.host;
    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (!path.endsWith('/api')) path = '$path/api';
    return uri.replace(host: host, path: path).toString();
  }

  // Design Constants
  static const double horizontalPadding = 20.0;
  static const double borderRadius = 12.0;
}
