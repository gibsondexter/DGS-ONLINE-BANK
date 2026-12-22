import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../savings/domain/entities/savings_plan.dart';
import '../../../savings/presentation/pages/create_plan_page.dart';
import '../../../savings/presentation/providers/savings_provider.dart';
import '../../../transactions/domain/entities/transaction_entity.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

enum _DashboardSection { home, history, statements, profile }

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage>
    with WidgetsBindingObserver {
  final ImagePicker _imagePicker = ImagePicker();
  bool _hasLoadedPlans = false;
  bool _hasLoadedTransactions = false;
  bool _isStartingDeposit = false;
  bool _isRefreshingPendingPayments = false;
  Timer? _pendingPaymentTimer;
  _DashboardSection _selectedSection = _DashboardSection.home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSavingsPlans());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pendingPaymentTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _hasLoadedTransactions) {
      unawaited(_refreshPendingPayments(showStatusChanges: true));
    }
  }

  Future<void> _loadSavingsPlans() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) {
      setState(() => _hasLoadedPlans = true);
      return;
    }

    final savingsProvider = context.read<SavingsProvider>();
    await savingsProvider.fetchPlans(user.id);
    if (!mounted) return;
    setState(() => _hasLoadedPlans = true);
    if (savingsProvider.error == null && savingsProvider.plans.isNotEmpty) {
      await _loadTransactions();
    }
  }

  Future<void> _loadTransactions() async {
    if (_hasLoadedTransactions) return;
    _hasLoadedTransactions = true;
    await context.read<TransactionProvider>().loadTransactions();
    await _refreshPendingPayments(showStatusChanges: false);
  }

  Future<void> _refreshPendingPayments({
    required bool showStatusChanges,
  }) async {
    if (!mounted || _isRefreshingPendingPayments) return;
    _isRefreshingPendingPayments = true;
    final transactionProvider = context.read<TransactionProvider>();
    final savingsProvider = context.read<SavingsProvider>();
    final userId = context.read<AuthProvider>().user?.id;
    final pendingBefore = {
      for (final transaction in transactionProvider.transactions)
        if (transaction.status == 'pending')
          transaction.id: transaction,
    };
    try {
      await transactionProvider.refreshPendingTransactions();
      if (userId != null) {
        await savingsProvider.fetchPlans(userId);
      }

      if (!mounted) return;
      if (showStatusChanges) {
        for (final previous in pendingBefore.values) {
          TransactionEntity? updated;
          for (final item in transactionProvider.transactions) {
            if (item.id == previous.id) {
              updated = item;
              break;
            }
          }
          if (updated == null || updated.status == 'pending') continue;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                updated.transactionType == 'withdrawal'
                    ? updated.status == 'success'
                        ? 'PayChangu confirmed your withdrawal and the savings balance was updated.'
                        : 'PayChangu could not complete the withdrawal.'
                    : updated.status == 'success'
                        ? 'Deposit confirmed and added to your savings balance.'
                        : 'The payment failed or was cancelled. No deposit was added.',
              ),
            ),
          );
        }
      }
    } finally {
      _isRefreshingPendingPayments = false;
      _syncPendingPaymentPolling();
    }
  }

  void _syncPendingPaymentPolling() {
    if (!mounted) return;
    final hasPendingTransaction = context
        .read<TransactionProvider>()
        .transactions
        .any(
          (transaction) =>
              transaction.status == 'pending',
        );
    if (hasPendingTransaction && _pendingPaymentTimer == null) {
      _pendingPaymentTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => unawaited(_refreshPendingPayments(showStatusChanges: true)),
      );
    } else if (!hasPendingTransaction) {
      _pendingPaymentTimer?.cancel();
      _pendingPaymentTimer = null;
    }
  }

  Future<void> _openCreatePlan() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CreatePlanPage()),
    );
    if (!mounted) return;
    if (context.read<SavingsProvider>().plans.isNotEmpty) {
      await _loadTransactions();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final savingsProvider = context.watch<SavingsProvider>();
    final hasSavingsPlan = savingsProvider.plans.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(_titleForSection()),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => context.read<AuthProvider>().signOut(),
          ),
        ],
      ),
      drawer: _hasLoadedPlans && hasSavingsPlan ? _buildDrawer(user) : null,
      body: !_hasLoadedPlans || (savingsProvider.isLoading && !hasSavingsPlan)
          ? const Center(child: CircularProgressIndicator())
          : savingsProvider.error != null && !hasSavingsPlan
          ? _buildPlanLoadError(savingsProvider.error!)
          : !hasSavingsPlan
          ? _buildPlanSetup(user?.fullName ?? 'there')
          : _buildSelectedSection(user, savingsProvider),
    );
  }

  String _titleForSection() => switch (_selectedSection) {
    _DashboardSection.home => 'DGS ONLINE BANK',
    _DashboardSection.history => 'History',
    _DashboardSection.statements => 'Statements',
    _DashboardSection.profile => 'Profile',
  };

  Widget _buildSelectedSection(
    UserEntity? user,
    SavingsProvider savingsProvider,
  ) {
    return switch (_selectedSection) {
      _DashboardSection.home => _buildHome(user, savingsProvider),
      _DashboardSection.history => _buildTransactionHistory(),
      _DashboardSection.statements => _buildStatements(),
      _DashboardSection.profile => _buildProfile(user),
    };
  }

  Widget _buildPlanLoadError(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 44),
            const SizedBox(height: 12),
            const Text(
              'Could not load your savings plans.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _loadSavingsPlans,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlanSetup(String name) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  color: Color(0xFFF1F4F7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.savings_outlined,
                  size: 44,
                  color: AppTheme.primaryBlue,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Welcome, $name',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppTheme.primaryBlue,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Set a savings goal to get started.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textGrey, height: 1.5),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _openCreatePlan,
                  icon: const Icon(Icons.add),
                  label: const Text('Create savings plan'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Drawer _buildDrawer(UserEntity? user) {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            DrawerHeader(
              margin: EdgeInsets.zero,
              decoration: const BoxDecoration(color: AppTheme.primaryBlue),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.white24,
                      backgroundImage: _profileImageProvider(
                        user?.profilePictureUrl,
                      ),
                      child: user?.profilePictureUrl == null
                          ? const Icon(Icons.person_outline, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      user?.fullName ?? 'DGS Online Bank',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (user != null)
                      Text(
                        user.email,
                        style: const TextStyle(color: Colors.white70),
                      ),
                  ],
                ),
              ),
            ),
            _drawerItem(
              icon: Icons.dashboard_outlined,
              label: 'Dashboard',
              section: _DashboardSection.home,
            ),
            _drawerItem(
              icon: Icons.history,
              label: 'History',
              section: _DashboardSection.history,
            ),
            _drawerItem(
              icon: Icons.receipt_long_outlined,
              label: 'Statements',
              section: _DashboardSection.statements,
            ),
            _drawerItem(
              icon: Icons.person_outline,
              label: 'Profile',
              section: _DashboardSection.profile,
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerItem({
    required IconData icon,
    required String label,
    required _DashboardSection section,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      selected: _selectedSection == section,
      onTap: () {
        Navigator.of(context).pop();
        setState(() => _selectedSection = section);
      },
    );
  }

  Widget _buildHome(UserEntity? user, SavingsProvider savingsProvider) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBalanceCard(
            savingsProvider.totalBalance,
            savingsProvider.plans,
          ),
          const SizedBox(height: 28),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(
                  () => _selectedSection = _DashboardSection.history,
                ),
                icon: const Icon(Icons.history),
                label: const Text('History'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(
                  () => _selectedSection = _DashboardSection.statements,
                ),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Statements'),
              ),
            ],
          ),
          const SizedBox(height: 28),
          _buildTransactionList(title: 'Recent transactions', limit: 5),
          const SizedBox(height: 28),
          Text(
            'My savings plan',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...savingsProvider.plans.map(_buildSavingsPlanCard),
        ],
      ),
    );
  }

  Widget _buildProfile(UserEntity? user) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        CircleAvatar(
          radius: 44,
          backgroundColor: const Color(0xFFF1F4F7),
          backgroundImage: _profileImageProvider(user?.profilePictureUrl),
          child: user?.profilePictureUrl == null
              ? const Icon(
                  Icons.person_outline,
                  size: 48,
                  color: AppTheme.primaryBlue,
                )
              : null,
        ),
        TextButton.icon(
          onPressed: user == null ? null : _editProfilePicture,
          icon: const Icon(Icons.edit_outlined),
          label: Text(user?.profilePictureUrl == null ? 'Add photo' : 'Change photo'),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            user?.fullName ?? 'Account holder',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 24),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Full name'),
                subtitle: Text(user?.fullName ?? 'Not available'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.email_outlined),
                title: const Text('Email'),
                subtitle: Text(user?.email ?? 'Not available'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.phone_outlined),
                title: const Text('Phone number'),
                subtitle: Text(
                  (user?.phoneNumber?.isNotEmpty ?? false)
                      ? user!.phoneNumber!
                      : 'Not added',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Member since'),
                subtitle: Text(
                  user == null
                      ? 'Not available'
                      : MaterialLocalizations.of(
                          context,
                        ).formatMediumDate(user.createdAt),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  ImageProvider<Object>? _profileImageProvider(String? picture) {
    if (picture == null || picture.isEmpty) return null;
    if (picture.startsWith('data:image/')) {
      final comma = picture.indexOf(',');
      if (comma > 0) return MemoryImage(base64Decode(picture.substring(comma + 1)));
      return null;
    }
    return NetworkImage(picture);
  }

  Future<void> _editProfilePicture() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    final controller = TextEditingController(text: user.profilePictureUrl ?? '');
    final result = await showDialog<({bool remove, String? url})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(user.profilePictureUrl == null ? 'Add profile photo' : 'Change profile photo'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Image URL',
            hintText: 'https://example.com/photo.jpg',
            prefixIcon: Icon(Icons.link_outlined),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              try {
                final image = await _imagePicker.pickImage(
                  source: ImageSource.gallery,
                  maxWidth: 600,
                  maxHeight: 600,
                  imageQuality: 70,
                );
                if (image == null) return;
                final bytes = await image.readAsBytes();
                if (bytes.length > 1000000) {
                  if (!dialogContext.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Choose a smaller image (under 1 MB).'),
                    ),
                  );
                  return;
                }
                final extension = image.name.toLowerCase().split('.').last;
                final mimeType = switch (extension) {
                  'png' => 'image/png',
                  'webp' => 'image/webp',
                  _ => 'image/jpeg',
                };
                if (!dialogContext.mounted) return;
                Navigator.pop(
                  dialogContext,
                  (
                    remove: false,
                    url: 'data:$mimeType;base64,${base64Encode(bytes)}',
                  ),
                );
              } catch (error) {
                if (!dialogContext.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not select photo: $error')),
                );
              }
            },
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
          if (user.profilePictureUrl != null)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, (remove: true, url: null)),
              child: const Text('Remove photo'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              (remove: false, url: controller.text.trim()),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;

    final url = result.remove ? null : result.url;
    if (url != null) {
      final uri = Uri.tryParse(url);
      final isDataImage = url.startsWith('data:image/') && url.length <= 1500000;
      if (!isDataImage &&
          (uri == null ||
              !uri.hasAuthority ||
              !{'http', 'https'}.contains(uri.scheme))) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid HTTP or HTTPS image URL.')),
        );
        return;
      }
    }

    final error = await context.read<AuthProvider>().updateProfilePicture(url);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? (result.remove ? 'Profile photo removed.' : 'Profile photo updated.'))),
    );
  }

  Widget _buildStatements() {
    final provider = context.watch<TransactionProvider>();
    final completed = provider.transactions
        .where((transaction) => transaction.status == 'success')
        .fold<int>(
          0,
          (total, transaction) =>
              total +
              (transaction.transactionType == 'withdrawal'
                  ? -transaction.amount
                  : transaction.amount),
        );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Account statement',
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Net completed transactions'),
                const SizedBox(height: 6),
                Text(
                  'MWK $completed',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppTheme.primaryBlue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _buildTransactionList(
          title: 'Successful transactions',
          successfulOnly: true,
        ),
      ],
    );
  }

  Widget _buildTransactionHistory() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [_buildTransactionList(title: 'All transactions')],
    );
  }

  Widget _buildTransactionList({
    required String title,
    int? limit,
    bool successfulOnly = false,
  }) {
    final provider = context.watch<TransactionProvider>();
    final visibleTransactions = successfulOnly
        ? provider.transactions
              .where((transaction) => transaction.status == 'success')
              .toList()
        : provider.transactions;
    final transactions = limit == null
        ? visibleTransactions
        : visibleTransactions.take(limit).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (limit == null)
              IconButton(
                tooltip: 'Refresh transactions',
                onPressed: provider.isLoading
                    ? null
                    : provider.loadTransactions,
                icon: const Icon(Icons.refresh),
              )
            else
              TextButton(
                onPressed: () => setState(
                  () => _selectedSection = _DashboardSection.history,
                ),
                child: const Text('View all'),
              ),
          ],
        ),
        if (provider.isLoading && visibleTransactions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (provider.error != null && visibleTransactions.isEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Could not load transactions'),
            subtitle: Text(provider.error!),
            trailing: IconButton(
              tooltip: 'Try again',
              onPressed: provider.loadTransactions,
              icon: const Icon(Icons.refresh),
            ),
          )
        else if (transactions.isEmpty && successfulOnly)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No successful transactions yet.',
            ),
          )
        else if (transactions.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No transactions yet.'),
          )
        else
          ...transactions.map(
            (transaction) => _transactionTile(context, transaction),
          ),
      ],
    );
  }

  Widget _transactionTile(BuildContext context, TransactionEntity transaction) {
    final statusLabel = switch (transaction.status) {
      'success' => 'Completed',
      'failed' => 'Failed',
      _ => 'Pending · tap to check',
    };
    final isWithdrawal = transaction.transactionType == 'withdrawal';
    final isSuccessful = transaction.status == 'success';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F4F7),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          isWithdrawal ? Icons.north_east_rounded : Icons.south_west_rounded,
          color: AppTheme.primaryBlue,
        ),
      ),
      title: Text(
        '${isWithdrawal ? 'Withdrawal' : 'Deposit'} · '
        '${isSuccessful ? (isWithdrawal ? '-' : '+') : ''}'
        '${transaction.currency} ${transaction.amount}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(statusLabel),
      trailing: Text(
        MaterialLocalizations.of(
          context,
        ).formatShortDate(transaction.createdAt),
        style: const TextStyle(fontSize: 12, color: AppTheme.textGrey),
      ),
      onTap: transaction.status == 'pending'
          ? () => _refreshTransaction(context, transaction)
          : null,
    );
  }

  Widget _buildSavingsPlanCard(SavingsPlan plan) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text('${(plan.progress * 100).round()}%'),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: plan.progress),
            const SizedBox(height: 8),
            Text(
              plan.type == PlanType.amountReached
                  ? 'MWK ${plan.currentBalance.toStringAsFixed(2)} of '
                        'MWK ${plan.targetAmount!.toStringAsFixed(2)}'
                  : 'Saved: MWK ${plan.currentBalance.toStringAsFixed(2)} · '
                        'Withdrawal date: ${DateFormat('yyyy-MM-dd').format(plan.targetDate!)}',
              style: const TextStyle(color: AppTheme.textGrey, fontSize: 13),
            ),
            if (plan.dailyAmount > 0)
              Text(
                'Daily savings goal: MWK ${plan.dailyAmount.toStringAsFixed(2)}',
                style: const TextStyle(color: AppTheme.textGrey, fontSize: 13),
              ),
            if (plan.canWithdraw() &&
                plan.currentBalance > 0 &&
                !plan.withdrawalRequested) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _requestWithdrawal(plan),
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('Withdraw'),
                ),
              ),
            ],
            if (plan.withdrawalRequested) ...[
              const SizedBox(height: 12),
              const Text(
                'Withdrawal processing.',
                style: TextStyle(color: AppTheme.textGrey),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _refreshTransaction(
    BuildContext context,
    TransactionEntity transaction,
  ) async {
    final provider = context.read<TransactionProvider>();
    final savingsProvider = context.read<SavingsProvider>();
    final userId = context.read<AuthProvider>().user?.id;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await provider.refreshTransaction(transaction.id);
      if (transaction.status == 'pending' && userId != null) {
        await savingsProvider.fetchPlans(userId);
      }
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _startDeposit() async {
    final transactionProvider = context.read<TransactionProvider>();
    final plans = context.read<SavingsProvider>().plans;
    if (plans.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final amountController = TextEditingController();
    var selectedPlanId = plans.first.id;
    final result = await showDialog<({String amount, String planId})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Make a deposit'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedPlanId,
                decoration: const InputDecoration(labelText: 'Savings plan'),
                items: plans
                    .map(
                      (plan) => DropdownMenuItem(
                        value: plan.id,
                        child: Text(plan.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => selectedPlanId = value);
                  }
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amountController,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount in MWK',
                  hintText: 'Any amount',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, (
                amount: amountController.text.trim(),
                planId: selectedPlanId,
              )),
              child: const Text('Continue to payment'),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    if (result == null) return;

    final amount = int.tryParse(result.amount);
    if (amount == null || amount <= 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Enter a valid whole-number amount.')),
      );
      return;
    }

    setState(() => _isStartingDeposit = true);
    try {
      final session = await transactionProvider.initiateDeposit(
        amount: amount,
        planId: result.planId,
      );
      if (!mounted) return;
      final checkoutOpened = await launchUrl(
        Uri.parse(session.checkoutUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!checkoutOpened) {
        throw Exception('Could not open the PayChangu checkout page.');
      }
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Payment started. Your balance updates after confirmation.',
          ),
        ),
      );
      await transactionProvider.loadTransactions();
      _syncPendingPaymentPolling();
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _isStartingDeposit = false);
    }
  }

  Future<void> _requestWithdrawal(SavingsPlan plan) async {
    final detailsController = TextEditingController();
    final nameController = TextEditingController();
    final amountController = TextEditingController(
      text: plan.currentBalance.floor().toString(),
    );
    var destinationType = 'mobile_money';
    final messenger = ScaffoldMessenger.of(context);
    final transactionProvider = context.read<TransactionProvider>();
    Map<String, List<Map<String, String>>> options;
    try {
      options = await transactionProvider.getPayoutOptions();
    } catch (error) {
      detailsController.dispose();
      nameController.dispose();
      amountController.dispose();
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(error.toString())));
      return;
    }
    final initialOperators = options['mobile_money'] ?? const [];
    var selectedProviderId =
        initialOperators.isEmpty ? '' : initialOperators.first['id'] ?? '';
    final details = await showDialog<({
      String type,
      String providerId,
      String destination,
      String name,
      String amount,
    })>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Withdraw from ${plan.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Text('Available: MWK ${plan.currentBalance.toStringAsFixed(2)}'),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount to withdraw (MWK)'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: destinationType,
                decoration: const InputDecoration(labelText: 'Send to'),
                items: const [
                  DropdownMenuItem(
                    value: 'mobile_money',
                    child: Text('Mobile money'),
                  ),
                  DropdownMenuItem(value: 'bank', child: Text('Bank account')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() {
                      destinationType = value;
                      final availableOptions =
                          options[value == 'bank' ? 'banks' : 'mobile_money'] ??
                              const [];
                      selectedProviderId = availableOptions.isEmpty
                          ? ''
                          : availableOptions.first['id'] ?? '';
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(destinationType),
                initialValue: selectedProviderId.isEmpty ? null : selectedProviderId,
                decoration: InputDecoration(
                  labelText: destinationType == 'bank' ? 'Bank' : 'Mobile money provider',
                ),
                items: (options[destinationType == 'bank' ? 'banks' : 'mobile_money'] ?? const [])
                    .map((option) => DropdownMenuItem<String>(
                          value: option['id'],
                          child: Text(option['name'] ?? ''),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => selectedProviderId = value);
                },
              ),
              const SizedBox(height: 12),
              if (destinationType == 'bank')
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Account holder name'),
                ),
              if (destinationType == 'bank') const SizedBox(height: 12),
              TextField(
                controller: detailsController,
                decoration: InputDecoration(
                  labelText: destinationType == 'bank'
                      ? 'Bank account number'
                      : 'Mobile money number',
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'PayChangu sends the amount entered. Fees may apply.',
                style: TextStyle(fontSize: 12),
              ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, (
                type: destinationType,
                providerId: selectedProviderId,
                destination: detailsController.text.trim(),
                name: nameController.text.trim(),
                amount: amountController.text.trim(),
              )),
              child: const Text('Pay out with PayChangu'),
            ),
          ],
        ),
      ),
    );
    final destinationDetails = detailsController.text.trim();
    detailsController.dispose();
    nameController.dispose();
    amountController.dispose();
    if (details == null) return;
    final amount = int.tryParse(details.amount);
    if (amount == null || amount <= 0 || amount > plan.currentBalance) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Enter an amount within the available balance.')),
      );
      return;
    }
    if (destinationDetails.length < 5 || details.providerId.isEmpty ||
        (details.type == 'bank' && details.name.length < 2)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Enter valid payout details.')),
      );
      return;
    }

    try {
      final payout = await transactionProvider.requestWithdrawal(
        planId: plan.id,
        destinationType: details.type,
        destinationDetails: destinationDetails,
        destinationName: details.name.isEmpty ? null : details.name,
        amount: amount,
        payoutProviderId: details.providerId,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(payout.status == 'success'
          ? 'Withdrawal complete: MWK $amount.'
              : 'Withdrawal submitted. Your balance updates after confirmation.'),
        ),
      );
      final userId = context.read<AuthProvider>().user?.id;
      if (userId != null && payout.status == 'success') {
        await context.read<SavingsProvider>().fetchPlans(userId);
      }
      await transactionProvider.loadTransactions();
      _syncPendingPaymentPolling();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Widget _buildBalanceCard(double balance, List<SavingsPlan> plans) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryBlue.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Total savings', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          Text(
            'MWK ${balance.toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isStartingDeposit ? null : _startDeposit,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.primaryBlue,
                disabledBackgroundColor: Colors.white70,
                minimumSize: const Size(0, 52),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _isStartingDeposit
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_circle_outline, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Deposit money',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
