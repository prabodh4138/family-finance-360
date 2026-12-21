import 'package:flutter/material.dart';
import '../services/platform_bridge.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';
import 'screenshot_import_screen.dart';

class TransactionsTab extends StatefulWidget {
  final AppStore store;
  const TransactionsTab({super.key, required this.store});

  @override
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportCsv() async {
    try {
      final csv = await widget.store.api.exportTransactionsCsv(month: widget.store.selectedMonth);
      await PlatformBridge.saveAndShareFile(
        filename: 'transactions_${widget.store.selectedMonth}.csv',
        content: csv,
        mimeType: 'text/csv',
      );
      if (mounted) showAppMessage(context, 'Transactions CSV ready to share/save.');
    } catch (e) {
      if (mounted) showAppMessage(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return RefreshIndicator(
      onRefresh: store.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                        onPressed: () => showTransactionSheet(context, store),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Txn'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ScreenshotImportScreen(store: store),
                            ),
                          );
                        },
                        icon: const Icon(Icons.document_scanner_outlined, size: 16),
                        label: const Text('Scan Screenshot'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _exportCsv,
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export Month Transactions CSV'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    labelText: 'Search description',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              store.searchQuery = '';
                              store.refreshTransactions();
                            },
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                  ),
                  onSubmitted: (val) {
                    store.searchQuery = val;
                    store.refreshTransactions();
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: store.filterType,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder(), isDense: true),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('All Types')),
                          DropdownMenuItem(value: 'expense', child: Text('Expenses')),
                          DropdownMenuItem(value: 'income', child: Text('Income')),
                          DropdownMenuItem(value: 'transfer', child: Text('Transfers')),
                        ],
                        onChanged: (v) {
                          store.filterType = v ?? '';
                          store.refreshTransactions();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: store.members.any((m) => m.id == store.filterMemberId) ? store.filterMemberId : '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Member', border: OutlineInputBorder(), isDense: true),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('All Members')),
                          ...store.members.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))),
                        ],
                        onChanged: (v) {
                          store.filterMemberId = v ?? '';
                          store.refreshTransactions();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (store.transactions.isEmpty)
            const EmptyView(icon: Icons.receipt_long_outlined, message: 'No matching transactions found.')
          else
            ...store.transactions.map((tx) {
              final isPositive = tx.transactionType == 'income' || tx.direction == 'in';
              final isTransfer = tx.transactionType == 'transfer';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SectionCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tx.description,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                            ),
                          ),
                          Text(
                            '${isPositive ? "+" : "−"}${AppFormatters.money(tx.amount)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: isPositive ? AppColors.primary : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${AppFormatters.shortDate(tx.transactionDate)} · ${tx.accountName ?? "Account"} · ${tx.categoryName ?? (tx.transferAccountName != null ? "↔ ${tx.transferAccountName}" : "General")} · ${tx.memberName ?? "Household"}',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                      if (!isTransfer)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => showTransactionSheet(context, store, editing: tx),
                              icon: const Icon(Icons.edit, size: 15),
                              label: const Text('Edit', style: TextStyle(fontSize: 11)),
                            ),
                            TextButton.icon(
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Delete Transaction'),
                                    content: Text('Delete "${tx.description}" (${AppFormatters.money(tx.amount)})?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                      FilledButton(
                                        style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                                        onPressed: () => Navigator.pop(ctx, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  try {
                                    await store.api.deleteTransaction(tx.id);
                                    await store.refreshAll();
                                    if (context.mounted) showAppMessage(context, 'Transaction deleted.');
                                  } catch (e) {
                                    if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                                  }
                                }
                              },
                              icon: const Icon(Icons.delete_outline, size: 15, color: AppColors.danger),
                              label: const Text('Delete', style: TextStyle(fontSize: 11, color: AppColors.danger)),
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
