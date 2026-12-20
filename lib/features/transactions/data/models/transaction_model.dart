import '../../domain/entities/transaction_entity.dart';

class TransactionModel extends TransactionEntity {
  const TransactionModel({
    required super.id,
    required super.reference,
    required super.amount,
    required super.currency,
    required super.status,
    required super.createdAt,
    super.transactionType,
    super.planId,
    super.destinationType,
    super.destinationDetails,
    super.checkoutUrl,
  });

  factory TransactionModel.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final reference = json['reference'];
    final amount = json['amount'];
    final currency = json['currency'];
    final status = json['status'];
    final createdAt = json['created_at'];
    if (id is! String ||
        reference is! String ||
        amount is! num ||
        currency is! String ||
        status is! String ||
        createdAt is! String) {
      throw const FormatException('The API returned an invalid transaction.');
    }

    return TransactionModel(
      id: id,
      reference: reference,
      amount: amount.toInt(),
      currency: currency,
      status: status,
      createdAt: DateTime.parse(createdAt),
      transactionType: json['transaction_type'] as String? ?? 'deposit',
      planId: json['plan_id'] as String?,
      destinationType: json['destination_type'] as String?,
      destinationDetails: json['destination_details'] as String?,
      checkoutUrl: json['checkout_url'] as String?,
    );
  }
}
