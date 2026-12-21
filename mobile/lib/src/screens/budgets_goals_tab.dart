import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

class BudgetsGoalsTab extends StatelessWidget {
  final AppStore store;
  const BudgetsGoalsTab({super.key, required this.store});

  Future<void> _showAddBudgetSheet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final limitCtrl = TextEditingController();
    final expenseCats = store.categories.where((c) => c.transactionType == 'expense').toList();
    String selectedCatId = '';
    var saving = false;
    String? err;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Create Monthly Budget', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Budget Name * (e.g. Monthly Groceries)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('b_cat_$selectedCatId'),
                initialValue: selectedCatId,
                decoration: const InputDecoration(labelText: 'Category (optional)'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Overall / General')),
                  ...expenseCats.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))),
                ],
                onChanged: (v) => setModalState(() => selectedCatId = v ?? ''),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: limitCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Monthly Limit (₹) *'),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (nameCtrl.text.trim().isEmpty || limitCtrl.text.trim().isEmpty) {
                          setModalState(() => err = 'Name and monthly limit are required.');
                          return;
                        }
                        setModalState(() {
                          saving = true;
                          err = null;
                        });
                        try {
                          await store.api.addBudget(
                            name: nameCtrl.text,
                            categoryId: selectedCatId.isEmpty ? null : selectedCatId,
                            monthlyLimit: limitCtrl.text.trim(),
                          );
                          await store.refreshAll();
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) showAppMessage(context, 'Budget created.');
                        } catch (e) {
                          setModalState(() {
                            saving = false;
                            err = e.toString();
                          });
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Budget'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddGoalSheet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    final initialCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController();
    var saving = false;
    String? err;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Create Savings Goal', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Goal Name * (e.g. Emergency Fund)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Target Amount (₹) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: initialCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Already Saved (₹)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes (optional)'),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (nameCtrl.text.trim().isEmpty || targetCtrl.text.trim().isEmpty) {
                            setModalState(() => err = 'Goal name and target amount are required.');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            await store.api.addSavingsGoal(
                              name: nameCtrl.text,
                              targetAmount: targetCtrl.text.trim(),
                              currentAmount: initialCtrl.text.trim().isEmpty ? '0' : initialCtrl.text.trim(),
                              notes: notesCtrl.text,
                            );
                            await store.refreshAll();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) showAppMessage(context, 'Savings goal added.');
                          } catch (e) {
                            setModalState(() {
                              saving = false;
                              err = e.toString();
                            });
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Create Goal'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _contributeGoal(BuildContext context, SavingsGoal goal) async {
    final amtCtrl = TextEditingController();
    var saving = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Contribute to ${goal.name}'),
          content: TextField(
            controller: amtCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Contribution Amount (₹)'),
            autofocus: true,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (amtCtrl.text.trim().isEmpty) return;
                      setDlgState(() => saving = true);
                      try {
                        await store.api.contributeSavingsGoal(goal.id, amtCtrl.text.trim());
                        await store.refreshAll();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) showAppMessage(context, 'Contribution recorded!');
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Add Funds'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: store.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Monthly Budgets', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              FilledButton.icon(
                onPressed: () => _showAddBudgetSheet(context),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Budget'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (store.budgets.isEmpty)
            const SectionCard(
              child: EmptyView(
                icon: Icons.account_balance_wallet_outlined,
                message: 'No monthly budgets set yet.',
              ),
            )
          else
            ...store.budgets.map((b) {
              final ratio = b.monthlyLimit > 0 ? (b.spentAmount / b.monthlyLimit) : 0.0;
              final isOver = b.spentAmount > b.monthlyLimit;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                if (b.categoryName != null)
                                  Text(b.categoryName!, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                              ],
                            ),
                          ),
                          StatusBadge(
                            text: isOver ? 'EXCEEDED' : '${(ratio * 100).toStringAsFixed(0)}%',
                            color: isOver ? AppColors.danger : AppColors.primary,
                          ),
                          IconButton(
                            onPressed: () async {
                              try {
                                await store.api.deleteBudget(b.id);
                                await store.refreshAll();
                              } catch (e) {
                                if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                              }
                            },
                            icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: const Color(0xFFE7EDE8),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isOver ? AppColors.danger : AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Spent: ${AppFormatters.money(b.spentAmount)}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isOver ? AppColors.danger : const Color(0xFF344C3C)),
                          ),
                          Text(
                            'Limit: ${AppFormatters.money(b.monthlyLimit)}',
                            style: const TextStyle(fontSize: 11, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),

          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Savings Goals', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              FilledButton.icon(
                onPressed: () => _showAddGoalSheet(context),
                icon: const Icon(Icons.flag_outlined, size: 16),
                label: const Text('Add Goal'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (store.savingsGoals.isEmpty)
            const SectionCard(
              child: EmptyView(
                icon: Icons.savings_outlined,
                message: 'No savings goals yet. Set a target for emergencies, home, or travel.',
              ),
            )
          else
            ...store.savingsGoals.map((g) {
              final ratio = g.targetAmount > 0 ? (g.currentAmount / g.targetAmount) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          ),
                          StatusBadge(
                            text: g.isCompleted ? 'COMPLETED' : '${(ratio * 100).clamp(0, 100).toStringAsFixed(0)}%',
                            color: g.isCompleted ? AppColors.primary : AppColors.blue,
                          ),
                          IconButton(
                            onPressed: () async {
                              try {
                                await store.api.deleteSavingsGoal(g.id);
                                await store.refreshAll();
                              } catch (e) {
                                if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                              }
                            },
                            icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                          ),
                        ],
                      ),
                      if (g.notes != null && g.notes!.isNotEmpty) ...[
                        Text(g.notes!, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                        const SizedBox(height: 6),
                      ],
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: const Color(0xFFE7EDE8),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            g.isCompleted ? AppColors.primary : AppColors.blue,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${AppFormatters.money(g.currentAmount)} / ${AppFormatters.money(g.targetAmount)}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          if (!g.isCompleted)
                            OutlinedButton(
                              onPressed: () => _contributeGoal(context, g),
                              child: const Text('+ Contribute'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
