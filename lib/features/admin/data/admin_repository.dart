import '../../../core/api/api_client.dart';

class AdminOverview {
  const AdminOverview({
    required this.accountCount,
    required this.newAccounts7d,
    required this.savingsPlanCount,
    required this.pendingTransactions,
    required this.completedTransactions,
    required this.completedVolume,
  });

  final int accountCount;
  final int newAccounts7d;
  final int savingsPlanCount;
  final int pendingTransactions;
  final int completedTransactions;
  final double completedVolume;

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    return AdminOverview(
      accountCount: (json['account_count'] as num).toInt(),
      newAccounts7d: (json['new_accounts_7d'] as num).toInt(),
      savingsPlanCount: (json['savings_plan_count'] as num).toInt(),
      pendingTransactions: (json['pending_transactions'] as num).toInt(),
      completedTransactions: (json['completed_transactions'] as num).toInt(),
      completedVolume: (json['completed_volume'] as num).toDouble(),
    );
  }
}

class AdminCustomer {
  const AdminCustomer({
    required this.id,
    required this.email,
    required this.fullName,
    required this.phoneNumber,
    required this.createdAt,
    required this.savingsPlanCount,
    required this.role,
  });

  final String id;
  final String email;
  final String fullName;
  final String? phoneNumber;
  final DateTime createdAt;
  final int savingsPlanCount;
  final String role;

  factory AdminCustomer.fromJson(Map<String, dynamic> json) {
    return AdminCustomer(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String? ?? '',
      phoneNumber: json['phone_number'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      savingsPlanCount: (json['savings_plan_count'] as num).toInt(),
      role: json['role'] as String? ?? 'customer',
    );
  }
}

class AdminTransaction {
  const AdminTransaction({
    required this.id,
    required this.reference,
    required this.amount,
    required this.currency,
    required this.status,
    required this.createdAt,
    required this.customerEmail,
    required this.customerName,
    required this.transactionType,
  });

  final String id;
  final String reference;
  final int amount;
  final String currency;
  final String status;
  final DateTime createdAt;
  final String customerEmail;
  final String customerName;
  final String transactionType;

  factory AdminTransaction.fromJson(Map<String, dynamic> json) {
    return AdminTransaction(
      id: json['id'] as String,
      reference: json['reference'] as String,
      amount: (json['amount'] as num).toInt(),
      currency: json['currency'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      customerEmail: json['customer_email'] as String,
      customerName: json['customer_name'] as String,
      transactionType: json['transaction_type'] as String? ?? 'deposit',
    );
  }
}

class AdminAuditEvent {
  const AdminAuditEvent({
    required this.id,
    required this.action,
    required this.createdAt,
    required this.adminEmail,
    required this.targetEmail,
  });

  final String id;
  final String action;
  final DateTime createdAt;
  final String adminEmail;
  final String? targetEmail;

  factory AdminAuditEvent.fromJson(Map<String, dynamic> json) {
    return AdminAuditEvent(
      id: json['id'] as String,
      action: json['action'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      adminEmail: json['admin_email'] as String,
      targetEmail: json['target_email'] as String?,
    );
  }
}

class AdminAccount {
  const AdminAccount({
    required this.id,
    required this.email,
    required this.fullName,
    required this.isBootstrapAdmin,
  });

  final String id;
  final String email;
  final String fullName;
  final bool isBootstrapAdmin;

  factory AdminAccount.fromJson(Map<String, dynamic> json) {
    return AdminAccount(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String? ?? '',
      isBootstrapAdmin: json['is_bootstrap_admin'] as bool? ?? false,
    );
  }
}

class AdminDailyReport {
  const AdminDailyReport({
    required this.date,
    required this.transactionCount,
    required this.successfulCount,
    required this.pendingCount,
    required this.failedCount,
    required this.recordedDepositTotal,
    required this.recordedWithdrawalTotal,
    required this.successfulDepositTotal,
    required this.successfulWithdrawalTotal,
    required this.successfulNetTotal,
    required this.transactions,
  });

  final String date;
  final int transactionCount;
  final int successfulCount;
  final int pendingCount;
  final int failedCount;
  final double recordedDepositTotal;
  final double recordedWithdrawalTotal;
  final double successfulDepositTotal;
  final double successfulWithdrawalTotal;
  final double successfulNetTotal;
  final List<AdminTransaction> transactions;

  factory AdminDailyReport.fromJson(Map<String, dynamic> json) {
    return AdminDailyReport(
      date: json['date'] as String,
      transactionCount: (json['transaction_count'] as num).toInt(),
      successfulCount: (json['successful_count'] as num).toInt(),
      pendingCount: (json['pending_count'] as num).toInt(),
      failedCount: (json['failed_count'] as num).toInt(),
      recordedDepositTotal: (json['recorded_deposit_total'] as num).toDouble(),
      recordedWithdrawalTotal: (json['recorded_withdrawal_total'] as num)
          .toDouble(),
      successfulDepositTotal: (json['successful_deposit_total'] as num)
          .toDouble(),
      successfulWithdrawalTotal: (json['successful_withdrawal_total'] as num)
          .toDouble(),
      successfulNetTotal: (json['successful_net_total'] as num).toDouble(),
      transactions: (json['transactions'] as List)
          .map(
            (item) => AdminTransaction.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
    );
  }
}

class AdminRepository {
  AdminRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<AdminOverview> getOverview() async {
    final response = await _apiClient.get('/admin/overview');
    final data = response['data'];
    if (data is! Map) {
      throw const FormatException('The API returned invalid admin metrics.');
    }
    return AdminOverview.fromJson(Map<String, dynamic>.from(data));
  }

  Future<List<AdminCustomer>> getCustomers({String? search}) async {
    final query = <String, String>{'limit': '100'};
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    final response = await _apiClient.get(
      '/admin/customers?${Uri(queryParameters: query).query}',
    );
    return _parseList(response, AdminCustomer.fromJson);
  }

  Future<AdminDailyReport> getDailyReport(DateTime date) async {
    final day = date.toIso8601String().substring(0, 10);
    final response = await _apiClient.get('/admin/reports/daily?date=$day');
    final data = response['data'];
    if (data is! Map) {
      throw const FormatException('The API returned an invalid daily report.');
    }
    return AdminDailyReport.fromJson(Map<String, dynamic>.from(data));
  }

  Future<Map<String, dynamic>> getCustomerStatement(
    String customerId, {
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final query = <String, String>{};
    if (fromDate != null) {
      query['from_date'] = fromDate.toIso8601String().substring(0, 10);
    }
    if (toDate != null) {
      query['to_date'] = toDate.toIso8601String().substring(0, 10);
    }
    final suffix = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
    final response = await _apiClient.get(
      '/admin/customers/$customerId/statement$suffix',
    );
    final data = response['data'];
    if (data is! Map) {
      throw const FormatException(
        'The API returned an invalid customer statement.',
      );
    }
    return Map<String, dynamic>.from(data);
  }

  Future<List<AdminTransaction>> getTransactions() async {
    final response = await _apiClient.get('/admin/transactions?limit=100');
    return _parseList(response, AdminTransaction.fromJson);
  }

  Future<List<AdminAuditEvent>> getAuditEvents() async {
    final response = await _apiClient.get('/admin/audit?limit=100');
    return _parseList(response, AdminAuditEvent.fromJson);
  }

  Future<List<AdminAccount>> getAdmins() async {
    final response = await _apiClient.get('/admin/admins');
    return _parseList(response, AdminAccount.fromJson);
  }

  Future<AdminAccount> promoteAdmin(String email) async {
    final response = await _apiClient.post('/admin/admins', {'email': email});
    final data = response['data'];
    if (data is! Map) {
      throw const FormatException('The API returned an invalid admin account.');
    }
    return AdminAccount.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> resetCustomerPassword({
    required String email,
    required String newPassword,
  }) async {
    await _apiClient.post('/admin/reset-password', {
      'email': email,
      'new_password': newPassword,
    });
  }

  List<T> _parseList<T>(
    Map<String, dynamic> response,
    T Function(Map<String, dynamic>) parse,
  ) {
    final data = response['data'];
    if (data is! List) {
      throw const FormatException('The API returned invalid admin records.');
    }
    return data
        .map((item) => parse(Map<String, dynamic>.from(item as Map)))
        .toList();
  }
}
