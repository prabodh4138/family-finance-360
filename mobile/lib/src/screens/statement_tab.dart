import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../services/platform_bridge.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

class StatementTab extends StatefulWidget {
  final AppStore store;
  final String? initialAccountId;

  const StatementTab({
    super.key,
    required this.store,
    this.initialAccountId,
  });

  @override
  State<StatementTab> createState() => _StatementTabState();
}

class _StatementTabState extends State<StatementTab> {
  String _selectedAccountId = '';
  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _toDate = DateTime.now();
  AccountStatement? _statement;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _syncDefaultAccount();
    _fetchStatement();
  }

  @override
  void didUpdateWidget(covariant StatementTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAccountId != null &&
        widget.initialAccountId != oldWidget.initialAccountId &&
        widget.store.accounts.any((a) => a.id == widget.initialAccountId)) {
      _selectedAccountId = widget.initialAccountId!;
      _fetchStatement();
    } else {
      _syncDefaultAccount();
    }
  }

  void _syncDefaultAccount() {
    final accs = widget.store.accounts;
    if (accs.isEmpty) {
      _selectedAccountId = '';
      return;
    }
    if (widget.initialAccountId != null && accs.any((a) => a.id == widget.initialAccountId)) {
      _selectedAccountId = widget.initialAccountId!;
      return;
    }
    if (_selectedAccountId.isEmpty || !accs.any((a) => a.id == _selectedAccountId)) {
      _selectedAccountId = accs.first.id;
    }
  }

  Future<void> _fetchStatement() async {
    _syncDefaultAccount();
    if (_selectedAccountId.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stmt = await widget.store.api.getStatement(
        _selectedAccountId,
        AppFormatters.ymd(_fromDate),
        AppFormatters.ymd(_toDate),
      );
      if (mounted) setState(() => _statement = stmt);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportCsv() async {
    if (_selectedAccountId.isEmpty) return;
    try {
      final fromStr = AppFormatters.ymd(_fromDate);
      final toStr = AppFormatters.ymd(_toDate);
      final csv = await widget.store.api.exportStatementCsv(_selectedAccountId, fromStr, toStr);
      await PlatformBridge.saveAndShareFile(
        filename: 'statement_${fromStr}_to_$toStr.csv',
        content: csv,
        mimeType: 'text/csv',
      );
      if (mounted) showAppMessage(context, 'Statement CSV ready to save/share.');
    } catch (e) {
      if (mounted) showAppMessage(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accs = widget.store.accounts;
    if (accs.isEmpty) {
      return const EmptyView(icon: Icons.account_balance, message: 'No accounts available yet.');
    }

    return RefreshIndicator(
      onRefresh: _fetchStatement,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Account Statement / Bank Ledger', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: accs.any((a) => a.id == _selectedAccountId) ? _selectedAccountId : accs.first.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Select Account', border: OutlineInputBorder()),
                  items: accs
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text('${a.name} (${AppFormatters.money(a.currentBalance)})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _selectedAccountId = v);
                    _fetchStatement();
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _fromDate,
                            firstDate: DateTime(2015),
                            lastDate: DateTime(2040),
                          );
                          if (picked != null) {
                            setState(() => _fromDate = picked);
                            _fetchStatement();
                          }
                        },
                        icon: const Icon(Icons.date_range, size: 15),
                        label: Text('From: ${AppFormatters.ymd(_fromDate)}', style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _toDate,
                            firstDate: DateTime(2015),
                            lastDate: DateTime(2040),
                          );
                          if (picked != null) {
                            setState(() => _toDate = picked);
                            _fetchStatement();
                          }
                        },
                        icon: const Icon(Icons.date_range, size: 15),
                        label: Text('To: ${AppFormatters.ymd(_toDate)}', style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                        onPressed: _loading ? null : _fetchStatement,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: Text(_loading ? 'Loading...' : 'Generate Ledger'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _exportCsv,
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('CSV'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            SectionCard(
              borderColor: AppColors.danger,
              child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            ),
          ],
          if (_statement != null) ...[
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.7,
              children: [
                KpiTile(
                  title: 'Opening Balance',
                  value: AppFormatters.money(_statement!.openingBalance),
                  subtitle: _statement!.fromDate,
                  icon: Icons.account_balance_wallet,
                  color: AppColors.muted,
                ),
                KpiTile(
                  title: 'Total Credits (+)',
                  value: AppFormatters.money(_statement!.totalCredits),
                  subtitle: 'Deposits & Transfers In',
                  icon: Icons.add_circle_outline,
                  color: AppColors.primary,
                ),
                KpiTile(
                  title: 'Total Debits (−)',
                  value: AppFormatters.money(_statement!.totalDebits),
                  subtitle: 'Expenses & Transfers Out',
                  icon: Icons.remove_circle_outline,
                  color: AppColors.danger,
                ),
                KpiTile(
                  title: 'Closing Balance',
                  value: AppFormatters.money(_statement!.closingBalance),
                  subtitle: _statement!.toDate,
                  icon: Icons.verified_outlined,
                  color: AppColors.blue,
                ),
              ],
            ),
            const SizedBox(height: 14),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ledger Entries (${_statement!.entries.length})',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  if (_statement!.entries.isEmpty)
                    const EmptyView(icon: Icons.menu_book, message: 'No entries found in selected date range.')
                  else
                    ..._statement!.entries.map((entry) {
                      final isCredit = entry.entryType == 'credit';
                      return Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(entry.description, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              '${AppFormatters.dateTimeLabel(entry.transactionDate)} · ${entry.memberName ?? "Household"} · ${entry.categoryName ?? entry.transferAccountName ?? ""}',
                              style: const TextStyle(fontSize: 10, color: AppColors.muted),
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  isCredit
                                      ? '+${AppFormatters.money(entry.creditAmount)}'
                                      : '−${AppFormatters.money(entry.debitAmount)}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: isCredit ? AppColors.primary : AppColors.danger,
                                  ),
                                ),
                                Text(
                                  'Bal: ${AppFormatters.money(entry.runningBalance)}',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF183326)),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                        ],
                      );
                    }),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
