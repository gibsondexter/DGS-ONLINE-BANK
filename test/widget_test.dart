import 'package:dgs_online_bank/features/auth/domain/entities/user_entity.dart';
import 'package:dgs_online_bank/features/auth/domain/repositories/auth_repository.dart';
import 'package:dgs_online_bank/features/auth/presentation/providers/auth_provider.dart';
import 'package:dgs_online_bank/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:dgs_online_bank/features/auth/presentation/pages/login_page.dart';
import 'package:dgs_online_bank/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:dgs_online_bank/features/savings/domain/entities/savings_plan.dart';
import 'package:dgs_online_bank/features/savings/domain/repositories/savings_repository.dart';
import 'package:dgs_online_bank/features/savings/presentation/providers/savings_provider.dart';
import 'package:dgs_online_bank/features/transactions/domain/entities/transaction_entity.dart';
import 'package:dgs_online_bank/features/transactions/domain/repositories/transaction_repository.dart';
import 'package:dgs_online_bank/features/transactions/presentation/providers/transaction_provider.dart';
import 'package:dgs_online_bank/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('shows the landing page when no user is signed in', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(_TestAuthRepository()),
        child: const DGSBankApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('DGS ONLINE BANK'), findsOneWidget);
    expect(
      find.text('Your Money, Your Future, Our Commitment.'),
      findsOneWidget,
    );
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('Already have an account?'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Your account at a glance'), findsNothing);
    expect(find.text('MK 1,250,000'), findsNothing);
    expect(find.text('RECENT ACTIVITY'), findsNothing);
    expect(find.text('Deposit'), findsWidgets);
    expect(find.text('Withdraw'), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Create Account'), findsNWidgets(2));
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Phone Number'), findsOneWidget);
    expect(find.text('Confirm Password'), findsOneWidget);
    final registrationEditors = find.byType(EditableText);
    expect(
      tester.widget<EditableText>(registrationEditors.at(3)).obscureText,
      isTrue,
    );
    await tester.ensureVisible(find.byTooltip('Show password'));
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<EditableText>(registrationEditors.at(3)).obscureText,
      isFalse,
    );
    await tester.ensureVisible(find.byTooltip('Show confirm password'));
    await tester.tap(find.byTooltip('Show confirm password'));
    await tester.pump();
    expect(
      tester.widget<EditableText>(registrationEditors.at(4)).obscureText,
      isFalse,
    );

    Navigator.of(tester.element(find.text('Join DGS Online Bank'))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Create savings plan'), findsOneWidget);
  });

  testWidgets('shows password visibility control on sign-in', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(_TestAuthRepository()),
        child: const MaterialApp(home: LoginPage()),
      ),
    );
    await tester.pump();

    final passwordField = find.byType(EditableText).at(1);
    expect(tester.widget<EditableText>(passwordField).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<EditableText>(passwordField).obscureText, isFalse);
  });

  testWidgets('shows a retry screen when restoring a saved session fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(_FailingAuthRepository()),
        child: const DGSBankApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Could not restore your sign-in session.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('validates password confirmation in reset flow', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(_TestAuthRepository()),
        child: const MaterialApp(home: ForgotPasswordPage()),
      ),
    );
    await tester.pump();

    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(find.text('Send reset code'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      'person@example.com',
    );
    await tester.tap(find.text('Send reset code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Reset code'), findsOneWidget);
    expect(find.text('Confirm new password'), findsOneWidget);
    final fields = find.byType(TextFormField);
    final editors = find.byType(EditableText);
    expect(tester.widget<EditableText>(editors.at(2)).obscureText, isTrue);
    await tester.ensureVisible(find.byTooltip('Show password'));
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<EditableText>(editors.at(2)).obscureText, isFalse);
    await tester.enterText(fields.at(1), '123456');
    await tester.ensureVisible(fields.at(2));
    await tester.enterText(fields.at(2), 'first-password');
    await tester.ensureVisible(fields.at(3));
    await tester.enterText(fields.at(3), 'different-password');
    final resetButton = find.widgetWithText(ElevatedButton, 'Reset password');
    await tester.ensureVisible(resetButton);
    await tester.tap(resetButton);
    await tester.pump();

    expect(find.text('Passwords do not match'), findsOneWidget);
  });

  testWidgets('requires a savings plan before showing the dashboard', (
    tester,
  ) async {
    final savingsRepository = _TestSavingsRepository();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) =>
                AuthProvider(_TestAuthRepository(currentUser: _testUser)),
          ),
          ChangeNotifierProvider(
            create: (_) => SavingsProvider(savingsRepository),
          ),
          ChangeNotifierProvider(
            create: (_) => TransactionProvider(_TestTransactionRepository()),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => context.watch<AuthProvider>().isAuthenticated
                ? const DashboardPage()
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Create your first savings plan to unlock your dashboard and deposits.',
      ),
      findsOneWidget,
    );
    expect(find.text('Deposit'), findsNothing);

    await tester.tap(find.text('Create savings plan'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Emergency fund');
    await tester.enterText(fields.at(1), '500000');
    final createButton = find.widgetWithText(
      ElevatedButton,
      'Create savings plan',
    );
    await tester.ensureVisible(createButton);
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(find.text('My savings plans'), findsOneWidget);
    expect(find.text('Emergency fund'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsWidgets);
    expect(find.text('Statements'), findsWidgets);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('History')),
    );
    await tester.pumpAndSettle();
    expect(find.text('All transactions'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Statements'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account statement'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('Profile')),
    );
    await tester.pumpAndSettle();
    expect(find.text('person@example.com'), findsOneWidget);
  });
}

class _TestAuthRepository implements AuthRepository {
  _TestAuthRepository({this.currentUser});

  final UserEntity? currentUser;

  @override
  Future<UserEntity?> getCurrentUser() async => currentUser;

  @override
  Future<UserEntity?> signInWithEmail({
    required String email,
    required String password,
  }) async => null;

  @override
  Future<void> requestPasswordReset(String email) async {}

  @override
  Future<UserEntity?> signInWithGoogle(String idToken) async => null;

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {}

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
  }) async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> updatePhoneNumber(String phoneNumber) async {}
}

class _FailingAuthRepository extends _TestAuthRepository {
  @override
  Future<UserEntity?> getCurrentUser() async {
    throw Exception('The API did not respond in time.');
  }
}

final _testUser = UserEntity(
  id: 'test-user',
  email: 'person@example.com',
  fullName: 'Test User',
  createdAt: DateTime(2025),
);

class _TestSavingsRepository implements SavingsRepository {
  final List<SavingsPlan> plans = [];

  @override
  Future<List<SavingsPlan>> getSavingsPlans(String userId) async => plans;

  @override
  Future<void> createSavingsPlan(SavingsPlan plan) async {
    plans.add(plan);
  }

  @override
  Future<void> deposit({
    required String planId,
    required double amount,
    required String transactionReference,
  }) async {}

  @override
  Future<void> withdraw({
    required String planId,
    required double amount,
  }) async {}
}

class _TestTransactionRepository implements TransactionRepository {
  @override
  Future<List<TransactionEntity>> getTransactions() async => [];

  @override
  Future<TransactionEntity> getTransaction(String id) async =>
      throw UnimplementedError();

  @override
  Future<TransactionEntity> getTransactionByReference(String reference) async =>
      throw UnimplementedError();

  @override
  Future<DepositSession> initiateDeposit({
    required int amount,
    required String planId,
  }) async => DepositSession(
    transaction: TransactionEntity(
      id: 'transaction',
      reference: 'reference',
      amount: amount,
      currency: 'MWK',
      status: 'pending',
      createdAt: DateTime(2025),
    ),
    checkoutUrl: 'https://example.com/checkout',
  );

  @override
  Future<TransactionEntity> requestWithdrawal({
    required String planId,
    required String destinationType,
    required String destinationDetails,
  }) async => throw UnimplementedError();
}
