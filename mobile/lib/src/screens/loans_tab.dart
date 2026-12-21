import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';

class LoansTab extends StatelessWidget {
  final AppStore store;
  const LoansTab({super.key, required this.store});

  Future<void> _deleteLoan(BuildContext context, LoanItem loan) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Loan Record?'),
        content: Text('Delete loan record for ${loan.personName}?'),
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
    if (confirm != true || !context.mounted) return;
    try {
      await store.api.deleteLoan(loan.id);
      await store.refreshAll();
      if (context.mounted) showAppMessage(context, 'Loan record deleted.');
    } catch (e) {
      if (context.mounted) showAppMessage(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = store.userProfile?.isAdmin ?? false;
    final totalLentPending = store.loans
        .where((l) => l.loanType == 'lent' && !l.isSettled)
        .fold<double>(0.0, (s, l) => s + l.remainingAmount);
    final totalBorrowedPending = store.loans
        .where((l) => l.loanType == 'borrowed' && !l.isSettled)
        .fold<double>(0.0, (s, l) => s + l.remainingAmount);

    final nowYmd = AppFormatters.ymd(DateTime.now());

    return RefreshIndicator(
      onRefresh: store.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Family Loans Ledger', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text(
                      'Track loans given & borrowed with loan dates and auto account updates.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => showLoanSheet(context, store),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New Loan'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: KpiTile(
                  title: 'Money Lent (To Receive)',
                  value: AppFormatters.money(totalLentPending),
                  subtitle: 'Active receivables',
                  icon: Icons.call_made,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: KpiTile(
                  title: 'Money Borrowed (Payable)',
                  value: AppFormatters.money(totalBorrowedPending),
                  subtitle: 'Active payables',
                  icon: Icons.call_received,
                  color: AppColors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (store.loans.isEmpty)
            const SectionCard(
              child: EmptyView(
                icon: Icons.handshake_outlined,
                message: 'No loans recorded yet. Tap "New Loan" to track money lent or borrowed.',
              ),
            )
          else
            ...store.loans.map((loan) {
              final progress = loan.principalAmount > 0
                  ? (loan.repaidAmount / loan.principalAmount).clamp(0.0, 1.0)
                  : 0.0;
              final isLent = loan.loanType == 'lent';
              final isOverdue = !loan.isSettled &&
                  loan.dueDate != null &&
                  loan.dueDate!.isNotEmpty &&
                  loan.dueDate!.compareTo(nowYmd) < 0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              loan.personName,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                          ),
                          StatusBadge(
                            text: isLent ? 'LENT' : 'BORROWED',
                            color: isLent ? AppColors.primary : AppColors.amber,
                          ),
                          const SizedBox(width: 6),
                          StatusBadge(
                            text: loan.isSettled ? 'SETTLED' : 'OPEN',
                            color: loan.isSettled ? AppColors.primary : AppColors.blue,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _LoanStat('Principal', AppFormatters.money(loan.principalAmount)),
                          ),
                          Expanded(
                            child: _LoanStat('Repaid', AppFormatters.money(loan.repaidAmount), color: AppColors.primary),
                          ),
                          Expanded(
                            child: _LoanStat(
                              'Remaining',
                              AppFormatters.money(loan.remainingAmount),
                              color: loan.isSettled ? AppColors.primary : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 7,
                          backgroundColor: const Color(0xFFE7EDE8),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            loan.isSettled ? AppColors.primary : AppColors.blue,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            '📅 Loan Date: ${AppFormatters.shortDate(loan.loanDate)}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF344C3C), fontWeight: FontWeight.w600),
                          ),
                          if (loan.dueDate != null && loan.dueDate!.isNotEmpty)
                            Text(
                              '⏰ Due: ${AppFormatters.shortDate(loan.dueDate)}${isOverdue ? " (Overdue)" : ""}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isOverdue ? AppColors.danger : AppColors.muted,
                              ),
                            ),
                          if (loan.memberName != null)
                            Text(
                              '👤 Member: ${loan.memberName}',
                              style: const TextStyle(fontSize: 11, color: AppColors.muted),
                            ),
                          if (loan.accountName != null)
                            Text(
                              '🏦 Account: ${loan.accountName}',
                              style: const TextStyle(fontSize: 11, color: AppColors.muted),
                            ),
                        ],
                      ),
                      if (loan.description != null && loan.description!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(loan.description!, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (!loan.isSettled)
                            FilledButton.tonalIcon(
                              onPressed: () => showLoanRepaySheet(context, store, loan),
                              icon: const Icon(Icons.payments_outlined, size: 16),
                              label: const Text('Record Repayment'),
                            ),
                          const Spacer(),
                          if (isAdmin)
                            TextButton.icon(
                              onPressed: () => _deleteLoan(context, loan),
                              icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.danger),
                              label: const Text('Delete', style: TextStyle(color: AppColors.danger)),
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

class _LoanStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _LoanStat(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color ?? const Color(0xFF183326)),
        ),
      ],
    );
  }
}
