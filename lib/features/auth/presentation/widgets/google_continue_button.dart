import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';
import '../../../../core/constants/constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';
import 'google_web_button_stub.dart'
    if (dart.library.js_interop) 'google_web_button_web.dart'
    as web_button;

class GoogleContinueButton extends StatefulWidget {
  const GoogleContinueButton({super.key});

  @override
  State<GoogleContinueButton> createState() => _GoogleContinueButtonState();
}

class _GoogleContinueButtonState extends State<GoogleContinueButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _authenticationEvents;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb && AppConstants.googleClientId.isNotEmpty) {
      _authenticationEvents = GoogleSignIn.instance.authenticationEvents.listen(
        _onAuthenticationEvent,
        onError: (Object error) => _showError(error.toString()),
      );
    }
  }

  @override
  void dispose() {
    _authenticationEvents?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const SizedBox(
        height: 54,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (kIsWeb && AppConstants.googleClientId.isNotEmpty) {
      return SizedBox(
        height: 54,
        width: double.infinity,
        child: web_button.buildGoogleButton(),
      );
    }

    if (AppConstants.googleClientId.isEmpty) {
      return Tooltip(
        message: 'Configure GOOGLE_CLIENT_ID to enable Google sign-in.',
        child: OutlinedButton.icon(
          onPressed: null,
          icon: const Text('G', style: TextStyle(fontSize: 20)),
          label: const Text('Google sign-in not configured'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 54),
          ),
        ),
      );
    }

    return OutlinedButton.icon(
      onPressed: _startNativeSignIn,
      icon: const Text(
        'G',
        style: TextStyle(
          color: AppTheme.primaryBlue,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      label: const Text('Continue with Google'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 54),
        foregroundColor: AppTheme.primaryBlue,
        side: const BorderSide(color: Color(0xFFD4DCE4)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _startNativeSignIn() async {
    if (AppConstants.googleClientId.isEmpty) {
      _showError(
        'Google sign-in needs a client ID. Configure GOOGLE_CLIENT_ID to enable it.',
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final account = await GoogleSignIn.instance.authenticate();
      await _exchangeGoogleToken(account);
    } catch (error) {
      _showError(error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onAuthenticationEvent(GoogleSignInAuthenticationEvent event) {
    if (event is GoogleSignInAuthenticationEventSignIn) {
      _exchangeGoogleToken(event.user);
    }
  }

  Future<void> _exchangeGoogleToken(GoogleSignInAccount account) async {
    if (!mounted) return;
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      _showError(
        'Google did not provide an identity token. Check OAuth setup.',
      );
      return;
    }

    setState(() => _isLoading = true);
    final error = await context.read<AuthProvider>().signInWithGoogle(idToken);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (error != null) {
      _showError(error);
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _showError(String error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }
}
