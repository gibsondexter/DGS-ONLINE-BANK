import '../entities/savings_plan.dart';

abstract class SavingsRepository {
  Future<List<SavingsPlan>> getSavingsPlans(String userId);
  
  Future<void> createSavingsPlan(SavingsPlan plan);
  
  Future<void> deposit({
    required String planId,
    required double amount,
    required String transactionReference,
  });

  Future<void> withdraw({
    required String planId,
    required double amount,
  });
}
