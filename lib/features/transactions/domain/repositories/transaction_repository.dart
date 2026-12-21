import '../entities/transaction_entity.dart';

abstract class TransactionRepository {
  Future<DepositSession> initiateDeposit({
    required int amount,
    required String planId,
  });

  Future<List<TransactionEntity>> getTransactions();

  Future<TransactionEntity> getTransaction(String id);

  Future<TransactionEntity> getTransactionByReference(String reference);

  Future<TransactionEntity> requestWithdrawal({
    required String planId,
    required String destinationType,
    required String destinationDetails,
  });
}
