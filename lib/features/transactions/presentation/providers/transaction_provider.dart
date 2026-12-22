import 'package:flutter/foundation.dart';
import '../../domain/entities/transaction_entity.dart';
import '../../domain/repositories/transaction_repository.dart';

class TransactionProvider extends ChangeNotifier {
  TransactionProvider(this._repository);

  final TransactionRepository _repository;
  List<TransactionEntity> _transactions = const [];
  bool _isLoading = false;
  String? _error;

  List<TransactionEntity> get transactions => _transactions;
  bool get isLoading => _isLoading;
  String? get error => _error;

  Future<void> loadTransactions() async {
    _isLoading = true;
    notifyListeners();
    try {
      _transactions = await _repository.getTransactions();
      _error = null;
    } catch (error) {
      _error = error.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<DepositSession> initiateDeposit({
    required int amount,
    required String planId,
  }) {
    return _repository.initiateDeposit(amount: amount, planId: planId);
  }

  Future<TransactionEntity> requestWithdrawal({
    required String planId,
    required int amount,
    required String destinationType,
    required String destinationDetails,
    required String? destinationName,
    required String payoutProviderId,
  }) {
    return _repository.requestWithdrawal(
      planId: planId,
      amount: amount,
      destinationType: destinationType,
      destinationDetails: destinationDetails,
      destinationName: destinationName,
      payoutProviderId: payoutProviderId,
    );
  }

  Future<Map<String, List<Map<String, String>>>> getPayoutOptions() =>
      _repository.getPayoutOptions();

  Future<void> refreshTransaction(String id) async {
    final transaction = await _repository.getTransaction(id);
    _transactions = [
      transaction,
      ..._transactions.where((item) => item.id != id),
    ];
    notifyListeners();
  }

  Future<TransactionEntity> verifyDepositByReference(String reference) async {
    final transaction = await _repository.getTransactionByReference(reference);
    _transactions = [
      transaction,
      ..._transactions.where((item) => item.id != transaction.id),
    ];
    notifyListeners();
    return transaction;
  }

  Future<void> refreshPendingTransactions() async {
    final pendingTransactions = _transactions
        .where(
          (transaction) => transaction.status == 'pending',
        )
        .toList(growable: false);
    for (final transaction in pendingTransactions) {
      try {
        await _repository.getTransaction(transaction.id);
      } catch (_) {
        // Keep the last known pending state when PayChangu is temporarily
        // unavailable. A later refresh can retry verification.
      }
    }
    await loadTransactions();
  }
}
