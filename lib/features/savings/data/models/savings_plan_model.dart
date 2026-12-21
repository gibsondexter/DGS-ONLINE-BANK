import '../../domain/entities/savings_plan.dart';

class SavingsPlanModel extends SavingsPlan {
  SavingsPlanModel({
    required super.id,
    required super.userId,
    required super.name,
    required super.targetAmount,
    super.targetDate,
    required super.currentBalance,
    super.dailyAmount,
    required super.type,
    super.isLocked,
    super.withdrawalRequested,
    required super.createdAt,
  });

  factory SavingsPlanModel.fromJson(Map<String, dynamic> json) {
    return SavingsPlanModel(
      id: json['id'],
      userId: json['user_id'],
      name: json['name'],
      targetAmount: (json['target_amount'] as num?)?.toDouble(),
      targetDate: json['target_date'] != null
          ? DateTime.parse(json['target_date'])
          : null,
      currentBalance: (json['current_balance'] as num).toDouble(),
      dailyAmount: (json['daily_amount'] as num? ?? 0.0).toDouble(),
      type: PlanType.values.firstWhere(
        (e) => e.toString().split('.').last == json['type'],
      ),
      isLocked: json['is_locked'] ?? true,
      withdrawalRequested: json['withdrawal_requested'] == true,
      createdAt: DateTime.parse(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'name': name,
      'target_amount': targetAmount,
      'target_date': targetDate?.toIso8601String(),
      'current_balance': currentBalance,
      'daily_amount': dailyAmount,
      'type': type.toString().split('.').last,
      'is_locked': isLocked,
      'withdrawal_requested': withdrawalRequested,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
