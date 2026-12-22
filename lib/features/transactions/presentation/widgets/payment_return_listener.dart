import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../savings/presentation/providers/savings_provider.dart';
import '../providers/transaction_provider.dart';

class PaymentReturnListener extends StatefulWidget {
  const PaymentReturnListener({required this.child, super.key});

  final Widget child;

  @override
  State<PaymentReturnListener> createState() => _PaymentReturnListenerState();
}

class _PaymentReturnListenerState extends State<PaymentReturnListener> {
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  late AuthProvider _authProvider;
  String? _pendingReference;
  bool _isVerifyingReturn = false;

  @override
  void initState() {
    super.initState();
    _authProvider = context.read<AuthProvider>();
    _authProvider.addListener(_processPendingReturn);
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleUri);
    _handleUri(Uri.base);
    unawaited(_readInitialLink());
  }

  Future<void> _readInitialLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) _handleUri(uri);
    } catch (_) {
      // A missing or unreadable initial link does not affect normal app use.
    }
  }

  void _handleUri(Uri uri) {
    String? reference;
    if (uri.scheme == 'dgs-online-bank' && uri.host == 'payment-return') {
      reference = uri.queryParameters['tx_ref'];
    } else {
      reference = uri.queryParameters['payment_tx_ref'];
    }
    if (reference == null ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(reference)) {
      return;
    }
    _pendingReference = reference;
    _processPendingReturn();
  }

  void _processPendingReturn() {
    if (!mounted ||
        _isVerifyingReturn ||
        _pendingReference == null ||
        _authProvider.isLoading ||
        !_authProvider.isAuthenticated) {
      return;
    }
    unawaited(_verifyAndRefresh(_pendingReference!));
  }

  Future<void> _verifyAndRefresh(String reference) async {
    _isVerifyingReturn = true;
    try {
      final transactionProvider = context.read<TransactionProvider>();
      final savingsProvider = context.read<SavingsProvider>();
      final userId = _authProvider.user?.id;
      final transaction = await transactionProvider.verifyDepositByReference(
        reference,
      );
      await transactionProvider.loadTransactions();
      if (userId != null) await savingsProvider.fetchPlans(userId);

      if (!mounted) return;
      final message = switch (transaction.status) {
        'success' => 'Deposit confirmed and added to your savings balance.',
        'failed' =>
          'The payment failed or was cancelled. No deposit was added.',
        _ =>
          'Payment is still pending verification. Your balance is unchanged.',
      };
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not verify the payment yet. It remains pending; try refreshing shortly.',
            ),
          ),
        );
      }
    } finally {
      _pendingReference = null;
      _isVerifyingReturn = false;
    }
  }

  @override
  void dispose() {
    _authProvider.removeListener(_processPendingReturn);
    _linkSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
