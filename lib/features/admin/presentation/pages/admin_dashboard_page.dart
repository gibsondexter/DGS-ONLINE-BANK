import 'package:flutter/material.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/admin_repository.dart';
import '../../data/statement_download.dart';
import 'package:provider/provider.dart';

enum _AdminSection { overview, customers, transactions, withdrawals, audit, administrators }

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  late final AdminRepository _repository = AdminRepository(ApiClient());
  final TextEditingController _customerSearchController =
      TextEditingController();
  _AdminSection _section = _AdminSection.overview;
  AdminOverview? _overview;
  List<AdminCustomer> _customers = const [];
  List<AdminAuditEvent> _auditEvents = const [];
  List<AdminAccount> _admins = const [];
  AdminDailyReport? _dailyReport;
  AdminWithdrawalOverview? _withdrawalOverview;
  DateTime _reportDate = DateTime.now();
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void dispose() {
    _customerSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final overview = await _repository.getOverview();
      final customers = await _repository.getCustomers(
        search: _customerSearchController.text,
      );
      final auditEvents = await _repository.getAuditEvents();
      final admins = await _repository.getAdmins();
      final withdrawals = await _repository.getWithdrawals();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _customers = customers;
        _auditEvents = auditEvents;
        _admins = admins;
        _withdrawalOverview = withdrawals;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          IconButton(
            tooltip: 'Refresh admin data',
            onPressed: _isLoading ? null : _loadDashboard,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => context.read<AuthProvider>().signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      drawer: _buildDrawer(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : _buildSection(),
    );
  }

  String get _title => switch (_section) {
    _AdminSection.overview => 'Admin overview',
    _AdminSection.customers => 'Customers',
    _AdminSection.transactions => 'Successful transactions',
    _AdminSection.withdrawals => 'Withdrawal schedule',
    _AdminSection.audit => 'Audit activity',
    _AdminSection.administrators => 'Administrators',
  };

  Widget _buildSection() => switch (_section) {
    _AdminSection.overview => _buildOverview(),
    _AdminSection.customers => _buildCustomers(),
    _AdminSection.transactions => _buildTransactions(),
    _AdminSection.withdrawals => _buildWithdrawals(),
    _AdminSection.audit => _buildAuditEvents(),
    _AdminSection.administrators => _buildAdministrators(),
  };

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 44),
            const SizedBox(height: 12),
            const Text(
              'Could not load admin data.',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadDashboard,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverview() {
    final overview = _overview!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 3 : 2;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GridView.count(
                crossAxisCount: columns,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.45,
                children: [
                  _metricCard(
                    'Accounts',
                    '${overview.accountCount}',
                    Icons.people_outline,
                  ),
                  _metricCard(
                    'New accounts · 7 days',
                    '${overview.newAccounts7d}',
                    Icons.person_add_alt_outlined,
                  ),
                  _metricCard(
                    'Savings plans',
                    '${overview.savingsPlanCount}',
                    Icons.savings_outlined,
                  ),
                  _metricCard(
                    'Successful transactions',
                    '${overview.completedTransactions}',
                    Icons.check_circle_outline,
                  ),
                  _metricCard(
                    'Successful volume',
                    'MWK ${overview.completedVolume.toStringAsFixed(0)}',
                    Icons.payments_outlined,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _metricCard(String title, String value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: AppTheme.primaryBlue),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.primaryBlue,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textGrey, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomers() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customerSearchController,
                  onSubmitted: (_) => _loadDashboard(),
                  decoration: const InputDecoration(
                    labelText: 'Search customer',
                    hintText: 'Name, email, or phone',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Search customers',
                onPressed: _isLoading ? null : _loadDashboard,
                icon: const Icon(Icons.search),
              ),
            ],
          ),
        ),
        Expanded(
          child: _customers.isEmpty
              ? const Center(child: Text('No customer accounts found.'))
              : ListView.separated(
                  itemCount: _customers.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final customer = _customers[index];
                    return ListTile(
                      onTap: () => _showCustomerSummary(customer),
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFFF1F4F7),
                        child: Text(
                          customer.fullName.isEmpty
                              ? '?'
                              : customer.fullName.substring(0, 1).toUpperCase(),
                          style: const TextStyle(color: AppTheme.primaryBlue),
                        ),
                      ),
                      title: Text(customer.fullName),
                      subtitle: Text(
                        '${customer.email}\n'
                        '${customer.phoneNumber ?? 'No phone'} · '
                        '${customer.savingsPlanCount} savings plans',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: 'Reset this customer password',
                        onPressed: () => _resetCustomerPassword(customer),
                        icon: const Icon(Icons.lock_reset_outlined),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showCustomerSummary(
    AdminCustomer customer, {
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    try {
      final summary = await _repository.getCustomerStatement(
        customer.id,
        fromDate: fromDate,
        toDate: toDate,
      );
      if (!mounted) return;
      final account = Map<String, dynamic>.from(summary['customer'] as Map);
      final statement = Map<String, dynamic>.from(summary['statement'] as Map);
      final plans = List<Map<String, dynamic>>.from(
        (summary['plans'] as List).map(
          (plan) => Map<String, dynamic>.from(plan as Map),
        ),
      );
      final transactions = List<Map<String, dynamic>>.from(
        (statement['transactions'] as List).map(
          (transaction) => Map<String, dynamic>.from(transaction as Map),
        ),
      ).where((transaction) => transaction['status'] == 'success').toList();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            customer.fullName.isEmpty ? customer.email : customer.fullName,
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Email: ${account['email']}'),
                  Text('Phone: ${account['phone_number'] ?? 'Not provided'}'),
                  Text('Role: ${account['role']}'),
                  const Divider(height: 24),
                  Text('Savings plans: ${plans.length}'),
                  ...plans.map(
                    (plan) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(plan['name'] as String),
                      subtitle: Text(
                        plan['target_amount'] == null
                            ? 'Balance MWK ${plan['current_balance']} / Withdrawal date ${plan['target_date']}'
                            : 'Balance MWK ${plan['current_balance']} / Target MWK ${plan['target_amount']}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Edit savings plan',
                        onPressed: () => _editCustomerPlan(customer, plan),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                  ),
                  const Divider(height: 24),
                  Text(
                    'Current savings balance: MWK ${statement['current_savings_balance']}\n'
                    'Successful transactions: ${transactions.length}\n'
                    'Deposits: MWK ${statement['successful_deposit_total']} · '
                    'Withdrawals: MWK ${statement['successful_withdrawal_total']} · '
                    'Net: MWK ${statement['net_total']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  ...transactions.map((transaction) {
                    final withdrawal =
                        transaction['transaction_type'] == 'withdrawal';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${withdrawal ? '-' : '+'}MWK ${transaction['amount']} · '
                        '${withdrawal ? 'Withdrawal' : 'Deposit'}',
                      ),
                      subtitle: Text(
                        MaterialLocalizations.of(context).formatMediumDate(
                          DateTime.parse(transaction['created_at'] as String),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final range = await showDateRangePicker(
                  context: dialogContext,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                  initialDateRange: fromDate == null || toDate == null
                      ? null
                      : DateTimeRange(start: fromDate, end: toDate),
                );
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (range != null) {
                  _showCustomerSummary(
                    customer,
                    fromDate: range.start,
                    toDate: range.end,
                  );
                }
              },
              icon: const Icon(Icons.date_range_outlined),
              label: const Text('Date range'),
            ),
            TextButton.icon(
              onPressed: () async {
                final csv = _customerStatementCsv(
                  account,
                  statement,
                  plans,
                  transactions,
                );
                final safeEmail = customer.email.replaceAll(
                  RegExp(r'[^a-zA-Z0-9]+'),
                  '-',
                );
                final filename = 'dgs-statement-$safeEmail.csv';
                final downloaded = await downloadStatementCsv(filename, csv);
                if (!dialogContext.mounted) return;
                if (!downloaded) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('CSV download is available in the web app.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download CSV'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load customer summary: $error')),
      );
    }
  }

  Future<void> _editCustomerPlan(
    AdminCustomer customer,
    Map<String, dynamic> plan,
  ) async {
    final nameController = TextEditingController(
      text: plan['name'] as String? ?? '',
    );
    final targetController = TextEditingController(
      text: plan['target_amount']?.toString() ?? '',
    );
    final dailyController = TextEditingController(
      text: plan['daily_amount']?.toString() ?? '0',
    );
    var type = plan['type'] as String? ?? 'amountReached';
    final rawTargetDate = plan['target_date'];
    DateTime? targetDate = rawTargetDate == null
        ? null
        : DateTime.tryParse(rawTargetDate.toString());

    final editedPlan = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit savings plan'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Plan name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Goal type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'amountReached',
                      child: Text('Target amount'),
                    ),
                    DropdownMenuItem(
                      value: 'dateReached',
                      child: Text('Target date'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => type = value);
                  },
                ),
                const SizedBox(height: 12),
                if (type == 'amountReached')
                  TextField(
                    controller: targetController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Target amount (MWK)',
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: dialogContext,
                        initialDate: targetDate ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (selected != null) {
                        setDialogState(() => targetDate = selected);
                      }
                    },
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      targetDate == null
                          ? 'Select target date'
                          : MaterialLocalizations.of(context)
                              .formatMediumDate(targetDate!),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: dailyController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Daily deposit (MWK)',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Current balance: MWK ${plan['current_balance']}. Completed transactions are unchanged.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final targetAmount = double.tryParse(targetController.text);
                final dailyAmount = double.tryParse(dailyController.text);
                if (nameController.text.trim().length < 3 ||
                    dailyAmount == null ||
                    dailyAmount < 0 ||
                    (type == 'amountReached' &&
                        (targetAmount == null || targetAmount <= 0)) ||
                    (type == 'dateReached' && targetDate == null)) {
                  return;
                }
                Navigator.pop(dialogContext, {
                  'name': nameController.text.trim(),
                  'type': type,
                  'target_amount': type == 'amountReached' ? targetAmount : null,
                  'target_date': type == 'dateReached'
                      ? targetDate!.toIso8601String().substring(0, 10)
                      : null,
                  'daily_amount': dailyAmount,
                });
              },
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    targetController.dispose();
    dailyController.dispose();
    if (editedPlan == null || !mounted) return;

    try {
      await _repository.updateCustomerPlan(
        customerId: customer.id,
        planId: plan['id'] as String,
        plan: editedPlan,
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Savings plan updated.')),
      );
      await _showCustomerSummary(customer);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update savings plan: $error')),
      );
    }
  }

  String _customerStatementCsv(
    Map<String, dynamic> account,
    Map<String, dynamic> statement,
    List<Map<String, dynamic>> plans,
    List<Map<String, dynamic>> transactions,
  ) {
    String cell(Object? value) {
      final text = value?.toString() ?? '';
      return '"${text.replaceAll('"', '""')}"';
    }

    final rows = <List<Object?>>[
      ['DGS Online Bank customer statement'],
      ['Customer', account['full_name']],
      ['Email', account['email']],
      ['Current savings balance (MWK)', statement['current_savings_balance']],
      ['Successful deposits (MWK)', statement['successful_deposit_total']],
      ['Successful withdrawals (MWK)', statement['successful_withdrawal_total']],
      ['Successful net (MWK)', statement['net_total']],
      [],
      ['Savings plan', 'Balance (MWK)', 'Target (MWK)', 'Status'],
      ...plans.map((plan) => [
        plan['name'],
        plan['current_balance'],
        plan['target_amount'],
        plan['withdrawal_ready'] == true ? 'Ready' : 'In progress',
      ]),
      [],
      ['Date', 'Type', 'Status', 'Amount', 'Currency', 'Reference'],
      ...transactions.map((transaction) => [
        transaction['created_at'],
        transaction['transaction_type'],
        transaction['status'],
        transaction['amount'],
        transaction['currency'],
        transaction['reference'],
      ]),
    ];
    return rows.map((row) => row.map(cell).join(',')).join('\r\n');
  }

  Future<void> _resetCustomerPassword(AdminCustomer customer) async {
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset customer password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Set a new password for ${customer.email}.'),
            const SizedBox(height: 16),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset password'),
          ),
        ],
      ),
    );
    final password = passwordController.text;
    final confirmedPassword = confirmController.text;
    passwordController.dispose();
    confirmController.dispose();

    if (!mounted) return;
    if (confirmed != true) return;
    final messenger = ScaffoldMessenger.of(context);
    if (password.length < 8) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 8 characters.'),
        ),
      );
      return;
    }
    if (password != confirmedPassword) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Passwords do not match.')),
      );
      return;
    }

    try {
      await _repository.resetCustomerPassword(
        email: customer.email,
        newPassword: password,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Password reset for ${customer.email}.')),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Widget _buildTransactions() {
    final report = _dailyReport;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Transactions by day',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              ),
            ),
            TextButton.icon(
              onPressed: _selectReportDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                MaterialLocalizations.of(context).formatShortDate(_reportDate),
              ),
            ),
          ],
        ),
        if (report == null)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Deposits MWK ${report.successfulDepositTotal.toStringAsFixed(2)} · '
                    'withdrawals MWK ${report.successfulWithdrawalTotal.toStringAsFixed(2)} · '
                    'net MWK ${report.successfulNetTotal.toStringAsFixed(2)}',
                  ),
                  Text(
                    'Successful transactions: ${report.successfulCount}',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (report.transactions.isEmpty)
            const Text('No successful transactions for this date.')
          else
            ...report.transactions.map(
              (transaction) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${transaction.transactionType == 'withdrawal' ? '-' : '+'}'
                  '${transaction.currency} ${transaction.amount} · '
                  '${transaction.transactionType}',
                ),
                subtitle: Text(
                  '${transaction.customerName} · ${transaction.customerEmail}\n'
                  'Ref: ${transaction.reference}',
                ),
                isThreeLine: true,
                trailing: Text(
                  MaterialLocalizations.of(context).formatTimeOfDay(
                    TimeOfDay.fromDateTime(transaction.createdAt),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildWithdrawals() {
    final overview = _withdrawalOverview;
    if (overview == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Upcoming plan withdrawals',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (overview.duePlans.isEmpty)
          const ListTile(title: Text('No plans due in this period.'))
        else
          ...overview.duePlans.map((plan) => Card(
                child: ListTile(
                  leading: const Icon(Icons.event_available_outlined),
                  title: Text(plan.planName),
                  subtitle: Text(
                    '${plan.customerName} · ${plan.customerEmail}\n'
                    '${plan.isAmountReady ? 'Goal reached' : 'Due ${MaterialLocalizations.of(context).formatShortDate(plan.targetDate!)}'}',
                  ),
                  isThreeLine: true,
                  trailing: Text('MWK ${plan.currentBalance.toStringAsFixed(2)}'),
                ),
              )),
      ],
    );
  }

  Future<void> _selectReportDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    setState(() {
      _reportDate = date;
      _dailyReport = null;
    });
    try {
      final report = await _repository.getDailyReport(date);
      if (mounted) setState(() => _dailyReport = report);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load daily report: $error')),
      );
    }
  }

  Widget _buildAuditEvents() {
    if (_auditEvents.isEmpty) {
      return const Center(child: Text('No admin activity recorded yet.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _auditEvents.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final event = _auditEvents[index];
        return ListTile(
          leading: const Icon(
            Icons.fact_check_outlined,
            color: AppTheme.primaryBlue,
          ),
          title: Text(event.action.replaceAll('.', ' ')),
          subtitle: Text(
            event.targetEmail == null
                ? event.adminEmail
                : '${event.adminEmail} → ${event.targetEmail}',
          ),
          trailing: Text(
            MaterialLocalizations.of(context).formatShortDate(event.createdAt),
          ),
        );
      },
    );
  }

  Widget _buildAdministrators() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _addAdministrator,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Add administrator'),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Promote an existing account to administrator.',
                style: TextStyle(color: AppTheme.textGrey),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _admins.isEmpty
              ? const Center(child: Text('No administrators found.'))
              : ListView.separated(
                  itemCount: _admins.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final admin = _admins[index];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF1F4F7),
                        child: Icon(
                          Icons.admin_panel_settings_outlined,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                      title: Text(
                        admin.fullName.isEmpty ? admin.email : admin.fullName,
                      ),
                      subtitle: Text(admin.email),
                      trailing: admin.isBootstrapAdmin
                          ? const Chip(label: Text('Owner'))
                          : const Chip(label: Text('Admin')),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _addAdministrator() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add administrator'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Existing account email',
            prefixIcon: Icon(Icons.email_outlined),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Grant admin access'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (email == null || email.isEmpty) return;
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final admin = await _repository.promoteAdmin(email);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Admin access granted to ${admin.email}.')),
      );
      await _loadDashboard();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Drawer _buildDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            const DrawerHeader(
              margin: EdgeInsets.zero,
              decoration: BoxDecoration(color: AppTheme.primaryBlue),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Text(
                  'DGS ADMIN',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _drawerItem(
              'Overview',
              Icons.dashboard_outlined,
              _AdminSection.overview,
            ),
            _drawerItem(
              'Customers',
              Icons.people_outline,
              _AdminSection.customers,
            ),
            _drawerItem(
              'Successful transactions',
              Icons.receipt_long_outlined,
              _AdminSection.transactions,
            ),
            _drawerItem(
              'Withdrawal schedule',
              Icons.account_balance_wallet_outlined,
              _AdminSection.withdrawals,
            ),
            _drawerItem(
              'Audit activity',
              Icons.fact_check_outlined,
              _AdminSection.audit,
            ),
            _drawerItem(
              'Administrators',
              Icons.admin_panel_settings_outlined,
              _AdminSection.administrators,
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerItem(String label, IconData icon, _AdminSection section) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      selected: _section == section,
      onTap: () {
        Navigator.of(context).pop();
        setState(() => _section = section);
        if (section == _AdminSection.transactions) {
          _loadDailyReport();
        }
      },
    );
  }

  Future<void> _loadDailyReport() async {
    setState(() => _dailyReport = null);
    try {
      final report = await _repository.getDailyReport(_reportDate);
      if (mounted) setState(() => _dailyReport = report);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load daily report: $error')),
      );
    }
  }
}
