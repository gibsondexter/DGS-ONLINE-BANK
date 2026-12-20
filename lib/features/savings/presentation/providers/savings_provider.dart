import 'package:flutter/material.dart';
import '../../domain/entities/savings_plan.dart';
import '../../domain/repositories/savings_repository.dart';

class SavingsProvider extends ChangeNotifier {
  final SavingsRepository _savingsRepository;
  List<SavingsPlan> _plans = [];
  bool _isLoading = false;
  String? _error;

  SavingsProvider(this._savingsRepository);

  List<SavingsPlan> get plans => _plans;
  bool get isLoading => _isLoading;
  String? get error => _error;

  double get totalBalance {
    return _plans.fold(0.0, (sum, plan) => sum + plan.currentBalance);
  }

  Future<void> fetchPlans(String userId) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _plans = await _savingsRepository.getSavingsPlans(userId);
    } catch (error) {
      _error = error.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createPlan(SavingsPlan plan) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _savingsRepository.createSavingsPlan(plan);
      await fetchPlans(plan.userId);
      if (_error != null) return _error;
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> deposit({
    required String planId,
    required String userId,
    required double amount,
    required String reference,
  }) async {
    try {
      await _savingsRepository.deposit(
        planId: planId,
        amount: amount,
        transactionReference: reference,
      );
      await fetchPlans(userId);
      return null;
    } catch (e) {
      return e.toString();
    }
  }
}
