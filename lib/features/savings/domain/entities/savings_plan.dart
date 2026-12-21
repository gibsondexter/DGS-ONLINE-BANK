enum PlanType { amountReached, dateReached }

class SavingsPlan {
  final String id;
  final String userId;
  final String name;
  final double? targetAmount;
  final DateTime? targetDate;
  final double currentBalance;
  final double dailyAmount; // Added for daily deposit settings
  final PlanType type;
  final bool isLocked;
  final bool withdrawalRequested;
  final DateTime createdAt;

  SavingsPlan({
    required this.id,
    required this.userId,
    required this.name,
    this.targetAmount,
    this.targetDate,
    required this.currentBalance,
    this.dailyAmount = 0.0,
    required this.type,
    this.isLocked = true,
    this.withdrawalRequested = false,
    required this.createdAt,
  });

  bool canWithdraw() {
    if (type == PlanType.amountReached) {
      return targetAmount != null && currentBalance >= targetAmount!;
    } else {
      if (targetDate == null) return false;
      final now = DateTime.now();
      return !DateTime(
        targetDate!.year,
        targetDate!.month,
        targetDate!.day,
      ).isAfter(DateTime(now.year, now.month, now.day));
    }
  }

  double get progress {
    if (type == PlanType.amountReached) {
      if (targetAmount == null || targetAmount == 0) return 0.0;
      return (currentBalance / targetAmount!).clamp(0.0, 1.0);
    } else {
      if (targetDate == null) return 0.0;
      final totalDuration = targetDate!.difference(createdAt).inSeconds;
      if (totalDuration == 0) return 1.0;
      final elapsedDuration = DateTime.now().difference(createdAt).inSeconds;
      return (elapsedDuration / totalDuration).clamp(0.0, 1.0);
    }
  }
}
