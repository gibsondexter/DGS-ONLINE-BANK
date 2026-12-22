import '../../../../core/api/api_client.dart';
import '../../domain/entities/transaction_entity.dart';
import '../../domain/repositories/transaction_repository.dart';
import '../models/transaction_model.dart';

class TransactionRepositoryImpl implements TransactionRepository {
  TransactionRepositoryImpl(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<DepositSession> initiateDeposit({
    required int amount,
    required String planId,
  }) async {
    final response = await _apiClient.post('/transactions/deposit', {
      'amount': amount,
      'plan_id': planId,
    });
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException(
        'The API returned an invalid deposit session.',
      );
    }
    final data = Map<String, dynamic>.from(rawData);
    final checkoutUrl = data['checkout_url'];
    if (checkoutUrl is! String || checkoutUrl.isEmpty) {
      throw const FormatException('The API did not return a checkout link.');
    }
    return DepositSession(
      transaction: TransactionModel.fromJson(data),
      checkoutUrl: checkoutUrl,
    );
  }

  @override
  Future<List<TransactionEntity>> getTransactions() async {
    final response = await _apiClient.get('/transactions');
    final rawData = response['data'];
    if (rawData is! List) {
      throw const FormatException(
        'The API returned invalid transaction history.',
      );
    }
    return rawData
        .map(
          (item) =>
              TransactionModel.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  @override
  Future<TransactionEntity> getTransaction(String id) async {
    final response = await _apiClient.get('/transactions/$id');
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException('The API returned an invalid transaction.');
    }
    return TransactionModel.fromJson(Map<String, dynamic>.from(rawData));
  }

  @override
  Future<TransactionEntity> getTransactionByReference(String reference) async {
    final response = await _apiClient.get(
      '/transactions/by-reference/${Uri.encodeComponent(reference)}',
    );
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException('The API returned an invalid transaction.');
    }
    return TransactionModel.fromJson(Map<String, dynamic>.from(rawData));
  }

  @override
  Future<TransactionEntity> requestWithdrawal({
    required String planId,
    required int amount,
    required String destinationType,
    required String destinationDetails,
    required String? destinationName,
    required String payoutProviderId,
  }) async {
    final response = await _apiClient.post('/transactions/withdraw', {
      'plan_id': planId,
      'amount': amount,
      'destination_type': destinationType,
      'destination_details': destinationDetails,
      if (destinationName != null) 'destination_name': destinationName,
      'payout_provider_id': payoutProviderId,
    });
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException(
        'The API returned an invalid withdrawal request.',
      );
    }
    return TransactionModel.fromJson(Map<String, dynamic>.from(rawData));
  }

  @override
  Future<Map<String, List<Map<String, String>>>> getPayoutOptions() async {
    final response = await _apiClient.get('/transactions/payout-options');
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException('The API returned invalid payout options.');
    }
    List<Map<String, String>> parseOptions(Object? value) {
      if (value is! List) return const [];
      return value.map((item) {
        final option = Map<String, dynamic>.from(item as Map);
        return {'id': option['id'] as String, 'name': option['name'] as String};
      }).toList();
    }
    final data = Map<String, dynamic>.from(rawData);
    return {
      'banks': parseOptions(data['banks']),
      'mobile_money': parseOptions(data['mobile_money']),
    };
  }
}
