import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'core/api/api_client.dart';
import 'core/constants/constants.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/auth/presentation/pages/landing_page.dart';
import 'features/admin/presentation/pages/admin_dashboard_page.dart';
import 'features/dashboard/presentation/pages/dashboard_page.dart';
import 'features/savings/data/repositories/savings_repository_impl.dart';
import 'features/savings/presentation/providers/savings_provider.dart';
import 'features/transactions/data/repositories/transaction_repository_impl.dart';
import 'features/transactions/presentation/widgets/payment_return_listener.dart';
import 'features/transactions/presentation/providers/transaction_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConstants.googleClientId.isNotEmpty) {
    await GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? AppConstants.googleClientId : null,
      serverClientId: kIsWeb ? null : AppConstants.googleClientId,
    );
  }

  final apiClient = ApiClient();
  final authRepository = AuthRepositoryImpl(apiClient);
  final savingsRepository = SavingsRepositoryImpl(apiClient);
  final transactionRepository = TransactionRepositoryImpl(apiClient);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider(authRepository)),
        ChangeNotifierProvider(
          create: (_) => SavingsProvider(savingsRepository),
        ),
        ChangeNotifierProvider(
          create: (_) => TransactionProvider(transactionRepository),
        ),
      ],
      child: const DGSBankApp(),
    ),
  );
}

class DGSBankApp extends StatelessWidget {
  const DGSBankApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DGS Online Bank',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const PaymentReturnListener(child: AuthWrapper()),
    );
  }
}

class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);

    if (authProvider.isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            color: Color(0xFFC5A059), // accentGold
          ),
        ),
      );
    }

    if (authProvider.initializationError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined, size: 44),
                  const SizedBox(height: 16),
                  const Text(
                    'Could not restore your sign-in session.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    authProvider.initializationError!,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: authProvider.retryCurrentUser,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  ),
                  TextButton(
                    onPressed: authProvider.clearInitializationError,
                    child: const Text('Continue to sign in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (authProvider.isAuthenticated) {
      if (authProvider.user?.role == 'admin') {
        return const AdminDashboardPage();
      }
      return const DashboardPage();
    }

    return const LandingPage();
  }
}
