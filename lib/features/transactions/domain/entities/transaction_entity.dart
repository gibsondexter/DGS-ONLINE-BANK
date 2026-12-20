class TransactionEntity {
  const TransactionEntity({
    required this.id,
    required this.reference,
    required this.amount,
    required this.currency,
    required this.status,
    required this.createdAt,
    this.transactionType = 'deposit',
    this.planId,
    this.destinationType,
    this.destinationDetails,
    this.checkoutUrl,
  });

  final String id;
  final String reference;
  final int amount;
  final String currency;
  final String status;
  final DateTime createdAt;
  final String transactionType;
  final String? planId;
  final String? destinationType;
  final String? destinationDetails;
  final String? checkoutUrl;
}

class DepositSession {
  const DepositSession({required this.transaction, required this.checkoutUrl});

  final TransactionEntity transaction;
  final String checkoutUrl;
}
