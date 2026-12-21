import '../../../../core/api/api_client.dart';
import '../../domain/entities/savings_plan.dart';
import '../../domain/repositories/savings_repository.dart';
import '../models/savings_plan_model.dart';

class SavingsRepositoryImpl implements SavingsRepository {
  final ApiClient _apiClient;

  SavingsRepositoryImpl(this._apiClient);

  @override
  Future<List<SavingsPlan>> getSavingsPlans(String userId) async {
    final response = await _apiClient.get('/savings/plans/$userId');
    final List<dynamic> data = response['data'];
    return data.map((json) => SavingsPlanModel.fromJson(json)).toList();
  }

  @override
  Future<void> createSavingsPlan(SavingsPlan plan) async {
    await _apiClient.post('/savings/plans', {
      'user_id': plan.userId,
      'name': plan.name,
      'target_amount': plan.type == PlanType.amountReached
          ? plan.targetAmount
          : null,
      'target_date': plan.targetDate?.toIso8601String().split('T').first,
      'daily_amount': plan.dailyAmount,
      'type': plan.type.toString().split('.').last,
    });
  }

  @override
  Future<void> deposit({
    required String planId,
    required double amount,
    required String transactionReference,
  }) async {
    await _apiClient.post('/transactions/deposit', {
      'plan_id': planId,
      'amount': amount,
      'reference': transactionReference, // PayChangu ref
    });
  }

  @override
  Future<void> withdraw({
    required String planId,
    required double amount,
  }) async {
    // Business logic for withdrawal verification happens in the Render backend
    await _apiClient.post('/transactions/withdraw', {
      'plan_id': planId,
      'amount': amount,
    });
  }
}
