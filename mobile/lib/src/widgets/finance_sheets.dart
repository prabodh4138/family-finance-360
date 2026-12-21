import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

String _resolveId(String? current, List<String> validIds, {bool fallbackToFirst = true}) {
  if (current != null && current.isNotEmpty && validIds.contains(current)) {
    return current;
  }
  return fallbackToFirst && validIds.isNotEmpty ? validIds.first : '';
}

Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial, {bool includeTime = true}) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2015),
    lastDate: DateTime(2040),
  );
  if (date == null || !context.mounted) return null;
  if (!includeTime) {
    return DateTime(date.year, date.month, date.day, 12, 0);
  }
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) {
    return DateTime(date.year, date.month, date.day, initial.hour, initial.minute);
  }
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

// =============================================================
// 1. Add / Edit Transaction Modal (with Inline Category Creator)
// =============================================================
Future<void> showTransactionSheet(
  BuildContext context,
  AppStore store, {
  TransactionItem? editing,
  String? defaultType,
}) async {
  if (store.accounts.isEmpty) {
    showAppMessage(context, 'Create an account before recording transactions.', isError: true);
    return;
  }

  var txType = editing != null
      ? (editing.transactionType == 'income' ? 'income' : 'expense')
      : (defaultType ?? 'expense');
  var accountId = _resolveId(
    editing?.accountId,
    store.accounts.map((a) => a.id).toList(),
  );
  var memberId = _resolveId(
    editing?.memberId,
    store.members.map((m) => m.id).toList(),
    fallbackToFirst: false,
  );
  var categoryId = _resolveId(
    editing?.categoryId,
    store.categories.where((c) => c.transactionType == txType).map((c) => c.id).toList(),
    fallbackToFirst: false,
  );
  var txDate = editing != null
      ? (DateTime.tryParse(editing.transactionDate)?.toLocal() ?? DateTime.now())
      : DateTime.now();

  final amountCtrl = TextEditingController(
    text: editing != null ? editing.amount.toStringAsFixed(2) : '',
  );
  final descCtrl = TextEditingController(text: editing?.description ?? '');
  final newCatCtrl = TextEditingController();
  var addingCat = false;
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final filteredCats = store.categories.where((c) => c.transactionType == txType).toList();
        final resolvedAcc = _resolveId(accountId, store.accounts.map((a) => a.id).toList());
        final accObj = store.accounts.firstWhere((a) => a.id == resolvedAcc);

        return Padding(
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
                Text(
                  editing != null ? 'Edit Transaction' : 'Add Transaction',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('Expense')),
                    ButtonSegment(value: 'income', label: Text('Income')),
                  ],
                  selected: {txType},
                  onSelectionChanged: (sel) {
                    setSheetState(() {
                      txType = sel.first;
                      categoryId = _resolveId(
                        categoryId,
                        store.categories.where((c) => c.transactionType == txType).map((c) => c.id).toList(),
                        fallbackToFirst: false,
                      );
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: resolvedAcc,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Account (Debited / Credited)',
                    border: OutlineInputBorder(),
                  ),
                  items: store.accounts
                      .map(
                        (a) => DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} (${AppFormatters.money(a.currentBalance)})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setSheetState(() => accountId = v ?? ''),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Amount (₹)',
                    border: const OutlineInputBorder(),
                    helperText: txType == 'expense'
                        ? 'Available: ${AppFormatters.money(accObj.currentBalance)}'
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. Groceries, Salary, Office expense',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: memberId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Family Member',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Household / Shared')),
                    ...store.members.map(
                      (m) => DropdownMenuItem(
                        value: m.id,
                        child: Text('${m.name} (${m.relationshipLabel})'),
                      ),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => memberId = v ?? ''),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _resolveId(
                          categoryId,
                          filteredCats.map((c) => c.id).toList(),
                          fallbackToFirst: false,
                        ),
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Uncategorized')),
                          ...filteredCats.map(
                            (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                          ),
                        ],
                        onChanged: (v) => setSheetState(() => categoryId = v ?? ''),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Add New Category',
                      onPressed: () => setSheetState(() {
                        addingCat = !addingCat;
                        newCatCtrl.clear();
                      }),
                      icon: Icon(addingCat ? Icons.close : Icons.add),
                    ),
                  ],
                ),
                if (addingCat) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: newCatCtrl,
                          decoration: const InputDecoration(
                            labelText: 'New Category Name',
                            hintText: 'e.g. Office (Sekura)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () async {
                                final clean = newCatCtrl.text.trim();
                                if (clean.length < 2) {
                                  setSheetState(() => errorText = 'Category name min 2 chars.');
                                  return;
                                }
                                setSheetState(() {
                                  busy = true;
                                  errorText = null;
                                });
                                try {
                                  final created = await store.api.addCategory(clean, txType);
                                  store.categories = await store.api.categories();
                                  setSheetState(() {
                                    categoryId = created.id;
                                    addingCat = false;
                                    newCatCtrl.clear();
                                  });
                                } catch (e) {
                                  setSheetState(() => errorText = e.toString());
                                } finally {
                                  setSheetState(() => busy = false);
                                }
                              },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(ctx, txDate);
                    if (picked != null) setSheetState(() => txDate = picked);
                  },
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text('Date & Time: ${AppFormatters.dateTimeLabel(txDate.toIso8601String())}'),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: busy
                      ? null
                      : () async {
                          final amt = double.tryParse(amountCtrl.text.trim());
                          if (amt == null || amt <= 0) {
                            setSheetState(() => errorText = 'Enter a valid amount greater than 0.');
                            return;
                          }
                          if (descCtrl.text.trim().length < 2) {
                            setSheetState(() => errorText = 'Enter a short description.');
                            return;
                          }
                          if (txType == 'expense' && accObj.currentBalance < amt) {
                            setSheetState(() => errorText =
                                'Insufficient balance in "${accObj.name}" (${AppFormatters.money(accObj.currentBalance)}).');
                            return;
                          }
                          setSheetState(() {
                            busy = true;
                            errorText = null;
                          });
                          try {
                            final resolvedCat = _resolveId(
                              categoryId,
                              filteredCats.map((c) => c.id).toList(),
                              fallbackToFirst: false,
                            );
                            final resolvedMem = _resolveId(
                              memberId,
                              store.members.map((m) => m.id).toList(),
                              fallbackToFirst: false,
                            );
                            if (editing != null) {
                              await store.api.editTransaction(
                                editing.id,
                                accountId: resolvedAcc,
                                memberId: resolvedMem.isEmpty ? null : resolvedMem,
                                categoryId: resolvedCat.isEmpty ? null : resolvedCat,
                                transactionType: txType,
                                amount: amt.toStringAsFixed(2),
                                description: descCtrl.text.trim(),
                                transactionDateIso: txDate.toUtc().toIso8601String(),
                              );
                            } else {
                              await store.api.addTransaction(
                                accountId: resolvedAcc,
                                memberId: resolvedMem.isEmpty ? null : resolvedMem,
                                categoryId: resolvedCat.isEmpty ? null : resolvedCat,
                                transactionType: txType,
                                amount: amt.toStringAsFixed(2),
                                description: descCtrl.text.trim(),
                                transactionDateIso: txDate.toUtc().toIso8601String(),
                                clientRequestId: DateTime.now().microsecondsSinceEpoch.toString(),
                              );
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            await store.refreshAll();
                            if (context.mounted) {
                              showAppMessage(context, editing != null ? 'Transaction updated.' : 'Transaction recorded.');
                            }
                          } catch (e) {
                            setSheetState(() => errorText = e.toString());
                          } finally {
                            setSheetState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Saving...' : editing != null ? 'Update Transaction' : 'Record Transaction'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

// =============================================================
// 2. Fund Transfer Modal
// =============================================================
Future<void> showTransferSheet(
  BuildContext context,
  AppStore store, {
  String? fromAccountId,
}) async {
  if (store.accounts.length < 2) {
    showAppMessage(context, 'You need at least 2 accounts to transfer funds.', isError: true);
    return;
  }

  var fromId = _resolveId(fromAccountId, store.accounts.map((a) => a.id).toList());
  var toId = store.accounts.firstWhere((a) => a.id != fromId).id;
  var memberId = '';
  var txDate = DateTime.now();
  final amountCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final fromAcc = store.accounts.firstWhere((a) => a.id == fromId);
        final destOptions = store.accounts.where((a) => a.id != fromId).toList();
        if (!destOptions.any((a) => a.id == toId)) {
          toId = destOptions.first.id;
        }
        final toAcc = destOptions.firstWhere((a) => a.id == toId);

        return Padding(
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
                const Text('Transfer Funds Between Accounts', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: fromId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'From Account (Source)',
                    border: OutlineInputBorder(),
                  ),
                  items: store.accounts
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text('${a.name} · ${a.memberName ?? "Shared"} (${AppFormatters.money(a.currentBalance)})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setSheetState(() {
                      fromId = v;
                      if (toId == fromId) {
                        toId = store.accounts.firstWhere((a) => a.id != fromId).id;
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: toId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'To Account (Destination)',
                    border: OutlineInputBorder(),
                  ),
                  items: destOptions
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text('${a.name} · ${a.memberName ?? "Shared"} (${AppFormatters.money(a.currentBalance)})'),
                          ))
                      .toList(),
                  onChanged: (v) => setSheetState(() => toId = v ?? toId),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: Text(
                    '${fromAcc.name} (${fromAcc.memberName ?? "Family"})  ➔  ${toAcc.name} (${toAcc.memberName ?? "Family"})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Transfer Amount (₹)',
                    border: const OutlineInputBorder(),
                    helperText: 'Available in source: ${AppFormatters.money(fromAcc.currentBalance)}',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. Monthly allowance, Cash withdrawal',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: memberId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Family Member (Optional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Household / Shared')),
                    ...store.members.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))),
                  ],
                  onChanged: (v) => setSheetState(() => memberId = v ?? ''),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(ctx, txDate);
                    if (picked != null) setSheetState(() => txDate = picked);
                  },
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text('Transfer Date: ${AppFormatters.dateTimeLabel(txDate.toIso8601String())}'),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: busy
                      ? null
                      : () async {
                          final amt = double.tryParse(amountCtrl.text.trim());
                          if (amt == null || amt <= 0) {
                            setSheetState(() => errorText = 'Enter valid transfer amount.');
                            return;
                          }
                          if (fromAcc.currentBalance < amt) {
                            setSheetState(() => errorText =
                                'Insufficient balance in "${fromAcc.name}". Available: ${AppFormatters.money(fromAcc.currentBalance)}.');
                            return;
                          }
                          setSheetState(() {
                            busy = true;
                            errorText = null;
                          });
                          try {
                            final msg = await store.api.transferFunds(
                              fromAccountId: fromId,
                              toAccountId: toId,
                              amount: amt.toStringAsFixed(2),
                              description: descCtrl.text.trim().isEmpty
                                  ? 'Account Transfer'
                                  : descCtrl.text.trim(),
                              transactionDateIso: txDate.toUtc().toIso8601String(),
                              memberId: memberId.isEmpty ? null : memberId,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            await store.refreshAll();
                            if (context.mounted) showAppMessage(context, msg);
                          } catch (e) {
                            setSheetState(() => errorText = e.toString());
                          } finally {
                            setSheetState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Transferring...' : 'Execute Fund Transfer'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

// =============================================================
// 3. Add / Edit Account Modal
// =============================================================
Future<void> showAccountSheet(
  BuildContext context,
  AppStore store, {
  AccountModel? editing,
}) async {
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  final balCtrl = TextEditingController(
    text: editing != null ? editing.openingBalance.toStringAsFixed(2) : '0.00',
  );
  var accType = editing?.accountType ?? 'bank';
  var ownerId = _resolveId(
    editing?.memberId,
    store.members.map((m) => m.id).toList(),
    fallbackToFirst: false,
  );
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => Padding(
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
              Text(
                editing != null ? 'Edit & Reassign Account' : 'Create Account',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Account Name',
                  hintText: 'e.g. SBI Savings, Cash Wallet',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: accType,
                decoration: const InputDecoration(labelText: 'Account Type', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'bank', child: Text('Bank Account')),
                  DropdownMenuItem(value: 'cash', child: Text('Cash in Hand')),
                  DropdownMenuItem(value: 'wallet', child: Text('Digital Wallet / UPI')),
                  DropdownMenuItem(value: 'credit_card', child: Text('Credit Card')),
                  DropdownMenuItem(value: 'investment', child: Text('Investment / Demat')),
                ],
                onChanged: (v) => setSheetState(() => accType = v ?? 'bank'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: ownerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Account Owner (Member)', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Joint / Shared Family Account')),
                  ...store.members.map((m) => DropdownMenuItem(
                        value: m.id,
                        child: Text('${m.name} (${m.relationshipLabel})'),
                      )),
                ],
                onChanged: (v) => setSheetState(() => ownerId = v ?? ''),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: balCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Opening Balance (₹)', border: OutlineInputBorder()),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 10),
                Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: busy
                    ? null
                    : () async {
                        if (nameCtrl.text.trim().length < 2) {
                          setSheetState(() => errorText = 'Enter account name.');
                          return;
                        }
                        final bal = double.tryParse(balCtrl.text.trim()) ?? 0.0;
                        setSheetState(() {
                          busy = true;
                          errorText = null;
                        });
                        try {
                          if (editing != null) {
                            await store.api.updateAccount(
                              editing.id,
                              name: nameCtrl.text.trim(),
                              accountType: accType,
                              openingBalance: bal.toStringAsFixed(2),
                              memberId: ownerId.isEmpty ? null : ownerId,
                            );
                          } else {
                            await store.api.addAccount(
                              name: nameCtrl.text.trim(),
                              accountType: accType,
                              openingBalance: bal.toStringAsFixed(2),
                              memberId: ownerId.isEmpty ? null : ownerId,
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          await store.refreshAll();
                          if (context.mounted) {
                            showAppMessage(context, editing != null ? 'Account updated.' : 'Account created.');
                          }
                        } catch (e) {
                          setSheetState(() => errorText = e.toString());
                        } finally {
                          setSheetState(() => busy = false);
                        }
                      },
                child: Text(busy ? 'Saving...' : editing != null ? 'Save Account Changes' : 'Create Account'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// =============================================================
// 4. Add Family Member & Account Modal (with Respective Family)
// =============================================================
Future<void> showAddMemberSheet(BuildContext context, AppStore store) async {
  final nameCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final accNameCtrl = TextEditingController();
  final accBalCtrl = TextEditingController(text: '0.00');
  final newFamCtrl = TextEditingController();

  var targetFamilyId = store.userProfile?.householdId ??
      (store.families.isNotEmpty ? store.families.first.id : '');
  var creatingFam = false;
  var relation = 'Spouse';
  var role = 'member';
  var createAccount = true;
  var accType = 'bank';
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => Padding(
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
              const Text('Add Family Member & Account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: targetFamilyId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Save to Respective Family',
                        border: OutlineInputBorder(),
                      ),
                      items: store.families.isNotEmpty
                          ? store.families
                              .map((f) => DropdownMenuItem(
                                    value: f.id,
                                    child: Text('🏠 ${f.name}${f.id == store.userProfile?.householdId ? " (Active)" : ""}'),
                                  ))
                              .toList()
                          : [
                              DropdownMenuItem(
                                value: targetFamilyId,
                                child: Text('🏠 ${store.userProfile?.householdName ?? "My Family"}'),
                              ),
                            ],
                      onChanged: (v) => setSheetState(() => targetFamilyId = v ?? targetFamilyId),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Create New Family',
                    onPressed: () => setSheetState(() {
                      creatingFam = !creatingFam;
                      newFamCtrl.clear();
                    }),
                    icon: Icon(creatingFam ? Icons.close : Icons.add_home_outlined),
                  ),
                ],
              ),
              if (creatingFam) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: newFamCtrl,
                        decoration: const InputDecoration(
                          labelText: 'New Family Name',
                          hintText: 'e.g. Parents Family',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (newFamCtrl.text.trim().length < 2) {
                                setSheetState(() => errorText = 'Family name min 2 chars.');
                                return;
                              }
                              setSheetState(() {
                                busy = true;
                                errorText = null;
                              });
                              try {
                                final created = await store.api.createFamily(
                                  newFamCtrl.text.trim(),
                                  currency: store.userProfile?.currency ?? 'INR',
                                );
                                store.families = await store.api.families();
                                setSheetState(() {
                                  targetFamilyId = created.id;
                                  creatingFam = false;
                                  newFamCtrl.clear();
                                });
                              } catch (e) {
                                setSheetState(() => errorText = e.toString());
                              } finally {
                                setSheetState(() => busy = false);
                              }
                            },
                      child: const Text('Create'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Member Name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: relation,
                      decoration: const InputDecoration(labelText: 'Relationship', border: OutlineInputBorder()),
                      items: const ['Self', 'Spouse', 'Child', 'Parent', 'Sibling', 'Other']
                          .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                          .toList(),
                      onChanged: (v) => setSheetState(() => relation = v ?? 'Other'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: role,
                      decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(value: 'member', child: Text('Member')),
                        DropdownMenuItem(value: 'admin', child: Text('Admin')),
                      ],
                      onChanged: (v) => setSheetState(() => role = v ?? 'member'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email Address (for login)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Temporary Password (Optional)',
                  hintText: 'Min 6 chars (changed on 1st login)',
                  border: OutlineInputBorder(),
                ),
              ),
              CheckboxListTile(
                value: createAccount,
                contentPadding: EdgeInsets.zero,
                title: const Text('Create an account for this member', style: TextStyle(fontSize: 13)),
                onChanged: (v) => setSheetState(() => createAccount = v ?? false),
              ),
              if (createAccount) ...[
                TextField(
                  controller: accNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Initial Account Name',
                    hintText: 'e.g. SBI Savings',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: accType,
                        decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'bank', child: Text('Bank')),
                          DropdownMenuItem(value: 'cash', child: Text('Cash')),
                          DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                        ],
                        onChanged: (v) => setSheetState(() => accType = v ?? 'bank'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: accBalCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Opening Balance', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
              ],
              if (errorText != null) ...[
                const SizedBox(height: 10),
                Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: busy
                    ? null
                    : () async {
                        final cleanName = nameCtrl.text.trim();
                        if (cleanName.length < 2) {
                          setSheetState(() => errorText = 'Enter member name (min 2 chars).');
                          return;
                        }
                        if (passCtrl.text.trim().isNotEmpty && passCtrl.text.trim().length < 6) {
                          setSheetState(() => errorText = 'Temporary password must be at least 6 characters.');
                          return;
                        }
                        setSheetState(() {
                          busy = true;
                          errorText = null;
                        });
                        try {
                          final resolvedAccName = createAccount
                              ? (accNameCtrl.text.trim().isNotEmpty
                                  ? accNameCtrl.text.trim()
                                  : "$cleanName's Bank Account")
                              : null;
                          final saved = await store.api.addMember(
                            name: cleanName,
                            relationshipLabel: relation,
                            email: emailCtrl.text.trim(),
                            role: role,
                            householdId: targetFamilyId.isEmpty ? null : targetFamilyId,
                            initialPassword: passCtrl.text.trim(),
                            initialAccountName: resolvedAccName,
                            initialAccountType: accType,
                            initialAccountBalance: accBalCtrl.text.trim().isEmpty ? '0.00' : accBalCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await store.refreshAll();
                          if (context.mounted) {
                            showAppMessage(
                              context,
                              'Member ${saved.name} saved to ${saved.householdName ?? "family"}.',
                            );
                          }
                        } catch (e) {
                          setSheetState(() => errorText = e.toString());
                        } finally {
                          setSheetState(() => busy = false);
                        }
                      },
                child: Text(
                  busy
                      ? 'Saving...'
                      : createAccount
                          ? 'Save Family Member & Account'
                          : 'Save Family Member',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// =============================================================
// 5. Record Loan & Loan Repayment Modals (with Calendar Dates)
// =============================================================
Future<void> showLoanSheet(BuildContext context, AppStore store) async {
  if (store.accounts.isEmpty) {
    showAppMessage(context, 'Create an account first.', isError: true);
    return;
  }
  final personCtrl = TextEditingController();
  final amountCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  var loanType = 'lent';
  var accountId = store.accounts.first.id;
  var memberId = store.members.isNotEmpty ? store.members.first.id : '';
  var loanDate = DateTime.now();
  DateTime? dueDate;
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final acc = store.accounts.firstWhere((a) => a.id == accountId);
        return Padding(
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
                const Text('Record Loan / Borrowing', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: personCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Person / Entity',
                    hintText: 'e.g. Avimanyu, Bank',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: loanType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Loan Type', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'lent', child: Text('Money Lent (Debits account)')),
                    DropdownMenuItem(value: 'borrowed', child: Text('Money Borrowed (Credits account)')),
                  ],
                  onChanged: (v) => setSheetState(() => loanType = v ?? 'lent'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(ctx, loanDate, includeTime: false);
                    if (picked != null) setSheetState(() => loanDate = picked);
                  },
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text('Loan Date: ${AppFormatters.shortDate(loanDate.toIso8601String())}'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: accountId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: loanType == 'lent' ? 'Account to Debit' : 'Account to Credit',
                    border: const OutlineInputBorder(),
                  ),
                  items: store.accounts
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text('${a.name} (${AppFormatters.money(a.currentBalance)})'),
                          ))
                      .toList(),
                  onChanged: (v) => setSheetState(() => accountId = v ?? accountId),
                ),
                const SizedBox(height: 12),
                if (store.members.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue: memberId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Family Member', border: OutlineInputBorder()),
                    items: store.members
                        .map((m) => DropdownMenuItem(value: m.id, child: Text('${m.name} (${m.relationshipLabel})')))
                        .toList(),
                    onChanged: (v) => setSheetState(() => memberId = v ?? ''),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Principal Amount (₹)',
                    border: const OutlineInputBorder(),
                    helperText: loanType == 'lent' ? 'Max available: ${AppFormatters.money(acc.currentBalance)}' : null,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(ctx, dueDate ?? DateTime.now().add(const Duration(days: 30)), includeTime: false);
                    if (picked != null) setSheetState(() => dueDate = picked);
                  },
                  icon: const Icon(Icons.event, size: 16),
                  label: Text(
                    dueDate == null ? 'Due Date (Optional)' : 'Due Date: ${AppFormatters.shortDate(dueDate!.toIso8601String())}',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Purpose / Notes', border: OutlineInputBorder()),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: busy
                      ? null
                      : () async {
                          final amt = double.tryParse(amountCtrl.text.trim());
                          if (personCtrl.text.trim().length < 2 || amt == null || amt <= 0) {
                            setSheetState(() => errorText = 'Enter valid person name and amount.');
                            return;
                          }
                          if (loanType == 'lent' && acc.currentBalance < amt) {
                            setSheetState(() => errorText = 'Insufficient balance in "${acc.name}".');
                            return;
                          }
                          setSheetState(() {
                            busy = true;
                            errorText = null;
                          });
                          try {
                            await store.api.addLoan(
                              personName: personCtrl.text.trim(),
                              loanType: loanType,
                              principalAmount: amt.toStringAsFixed(2),
                              accountId: accountId,
                              memberId: memberId.isEmpty ? null : memberId,
                              loanDateIso: loanDate.toUtc().toIso8601String(),
                              dueDateIso: dueDate?.toUtc().toIso8601String(),
                              description: descCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            await store.refreshAll();
                            if (context.mounted) showAppMessage(context, 'Loan recorded successfully.');
                          } catch (e) {
                            setSheetState(() => errorText = e.toString());
                          } finally {
                            setSheetState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Saving...' : 'Save Loan Record'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showLoanRepaySheet(BuildContext context, AppStore store, LoanItem loan) async {
  if (store.accounts.isEmpty) return;
  final amountCtrl = TextEditingController(text: loan.remainingAmount.toStringAsFixed(2));
  final notesCtrl = TextEditingController();
  var accountId = _resolveId(loan.accountId, store.accounts.map((a) => a.id).toList());
  var memberId = _resolveId(loan.memberId, store.members.map((m) => m.id).toList(), fallbackToFirst: false);
  var repayDate = DateTime.now();
  var busy = false;
  String? errorText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => Padding(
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
              Text('Repayment: ${loan.personName}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Remaining balance: ${AppFormatters.money(loan.remainingAmount)}', style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await _pickDateTime(ctx, repayDate, includeTime: false);
                  if (picked != null) setSheetState(() => repayDate = picked);
                },
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text('Repayment Date: ${AppFormatters.shortDate(repayDate.toIso8601String())}'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Repayment Amount (₹)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: accountId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: loan.loanType == 'lent' ? 'Account to Credit' : 'Account to Debit',
                  border: const OutlineInputBorder(),
                ),
                items: store.accounts
                    .map((a) => DropdownMenuItem(value: a.id, child: Text('${a.name} (${AppFormatters.money(a.currentBalance)})')))
                    .toList(),
                onChanged: (v) => setSheetState(() => accountId = v ?? accountId),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: memberId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Family Member Attributed', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Household / Shared')),
                  ...store.members.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))),
                ],
                onChanged: (v) => setSheetState(() => memberId = v ?? ''),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Reference / Notes', border: OutlineInputBorder()),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 10),
                Text(errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: busy
                    ? null
                    : () async {
                        final amt = double.tryParse(amountCtrl.text.trim());
                        if (amt == null || amt <= 0) {
                          setSheetState(() => errorText = 'Enter valid amount.');
                          return;
                        }
                        setSheetState(() {
                          busy = true;
                          errorText = null;
                        });
                        try {
                          await store.api.recordLoanRepayment(
                            loan.id,
                            amount: amt.toStringAsFixed(2),
                            accountId: accountId,
                            memberId: memberId.isEmpty ? null : memberId,
                            repaymentDateIso: repayDate.toUtc().toIso8601String(),
                            notes: notesCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await store.refreshAll();
                          if (context.mounted) showAppMessage(context, 'Loan repayment recorded.');
                        } catch (e) {
                          setSheetState(() => errorText = e.toString());
                        } finally {
                          setSheetState(() => busy = false);
                        }
                      },
                child: Text(busy ? 'Saving...' : 'Confirm Repayment'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
