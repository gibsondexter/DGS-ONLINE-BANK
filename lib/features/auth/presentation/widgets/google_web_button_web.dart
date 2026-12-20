import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart';

Widget buildGoogleButton() => renderButton(
  configuration: GSIButtonConfiguration(
    text: GSIButtonText.continueWith,
    theme: GSIButtonTheme.outline,
    size: GSIButtonSize.large,
    shape: GSIButtonShape.rectangular,
    logoAlignment: GSIButtonLogoAlignment.left,
    minimumWidth: 280,
  ),
);
