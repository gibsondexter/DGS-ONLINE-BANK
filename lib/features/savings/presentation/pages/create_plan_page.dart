import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../domain/entities/savings_plan.dart';
import '../providers/savings_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

class CreatePlanPage extends StatefulWidget {
  const CreatePlanPage({super.key});

  @override
  State<CreatePlanPage> createState() => _CreatePlanPageState();
}

class _CreatePlanPageState extends State<CreatePlanPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _amountController = TextEditingController();
  final _dailyAmountController = TextEditingController();

  PlanType _selectedType = PlanType.amountReached;
  DateTime? _selectedDate;

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _dailyAmountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final savingsProvider = Provider.of<SavingsProvider>(context);
    final userId = Provider.of<AuthProvider>(context).user?.id ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('New Savings Plan')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Professional Saving Goal',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Choose whether withdrawals unlock when you reach a savings amount or a date.',
                style: TextStyle(color: Colors.redAccent, fontSize: 13),
              ),
              const SizedBox(height: 30),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Plan Name (e.g., Business Fund)',
                ),
                validator: (value) =>
                    (value?.length ?? 0) > 2 ? null : 'Enter a valid name',
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<PlanType>(
                initialValue: _selectedType,
                decoration: const InputDecoration(labelText: 'Plan Lock Type'),
                items: const [
                  DropdownMenuItem(
                    value: PlanType.amountReached,
                    child: Text('Target Amount'),
                  ),
                  DropdownMenuItem(
                    value: PlanType.dateReached,
                    child: Text('Target Date'),
                  ),
                ],
                onChanged: (val) => setState(() => _selectedType = val!),
              ),
              const SizedBox(height: 20),
              if (_selectedType == PlanType.amountReached) ...[
                TextFormField(
                  controller: _amountController,
                  decoration: const InputDecoration(
                    labelText: 'Target Amount (MK)',
                    prefixText: 'MK ',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) => (double.tryParse(value ?? '') ?? 0) > 0
                      ? null
                      : 'Enter a valid target amount',
                ),
                const SizedBox(height: 20),
              ],
              if (_selectedType == PlanType.dateReached)
                ListTile(
                  title: Text(
                    _selectedDate == null
                        ? 'Select target date'
                        : 'Withdrawal Date: ${DateFormat('yyyy-MM-dd').format(_selectedDate!)}',
                  ),
                  trailing: const Icon(Icons.calendar_today),
                  tileColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  onTap: () async {
                    final today = DateUtils.dateOnly(DateTime.now());
                    final date = await showDatePicker(
                      context: context,
                      initialDate:
                          _selectedDate ?? today.add(const Duration(days: 30)),
                      firstDate: today.add(const Duration(days: 1)),
                      lastDate: today.add(const Duration(days: 3650)),
                    );
                    if (date != null) setState(() => _selectedDate = date);
                  },
                ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _dailyAmountController,
                decoration: const InputDecoration(
                  labelText: 'Daily savings amount (Optional)',
                  prefixText: 'MK ',
                  hintText: '0.00',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  final amount = double.tryParse(value.trim());
                  return amount != null && amount >= 0
                      ? null
                      : 'Enter a valid daily amount';
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'This is a savings target only. You can deposit any amount manually; no automatic payment will be taken.',
                style: TextStyle(color: Colors.black54, fontSize: 13),
              ),
              const SizedBox(height: 40),
              if (savingsProvider.isLoading)
                const Center(child: CircularProgressIndicator())
              else
                ElevatedButton(
                  onPressed: () async {
                    if (_formKey.currentState?.validate() == true) {
                      if (_selectedType == PlanType.dateReached &&
                          _selectedDate == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please select a date')),
                        );
                        return;
                      }

                      final newPlan = SavingsPlan(
                        id: '', // Generated by backend
                        userId: userId,
                        name: _nameController.text.trim(),
                        targetAmount: _selectedType == PlanType.amountReached
                            ? double.parse(_amountController.text.trim())
                            : null,
                        targetDate: _selectedDate,
                        currentBalance: 0.0,
                        dailyAmount:
                            double.tryParse(_dailyAmountController.text) ?? 0.0,
                        type: _selectedType,
                        createdAt: DateTime.now(),
                      );

                      final messenger = ScaffoldMessenger.of(context);
                      final navigator = Navigator.of(context);
                      final error = await savingsProvider.createPlan(newPlan);
                      if (!mounted) return;
                      if (error != null) {
                        messenger.showSnackBar(SnackBar(content: Text(error)));
                        return;
                      }
                      navigator.pop();
                    }
                  },
                  child: const Text('Create savings plan'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
