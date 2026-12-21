import 'package:flutter/material.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';
import 'screenshot_import_screen.dart';

class DashboardTab extends StatefulWidget {
  final AppStore store;
  final void Function(int tabIndex, {String? accountIdForStatement}) onNavigateTab;

  const DashboardTab({
    super.key,
    required this.store,
    required this.onNavigateTab,
  });

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  int _tipIdx = 0;

  Future<void> _pickMonth() async {
    final parts = widget.store.selectedMonth.split('-');
    final initial = DateTime(
      int.tryParse(parts[0]) ?? DateTime.now().year,
      parts.length > 1 ? (int.tryParse(parts[1]) ?? DateTime.now().month) : DateTime.now().month,
      1,
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: DateTime(2040),
    );
    if (picked != null) {
      widget.store.selectedMonth = AppFormatters.ym(picked);
      await widget.store.refreshAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final user = store.userProfile;
    final sum = store.summary;
    final wish = GreetingWish.now();
    final firstName = (user?.fullName ?? 'Family').split(' ').first;

    final bankTotal = store.accounts
        .where((a) => a.accountType == 'bank')
        .fold<double>(0.0, (s, a) => s + a.currentBalance);
    final cashTotal = store.accounts
        .where((a) => a.accountType == 'cash')
        .fold<double>(0.0, (s, a) => s + a.currentBalance);

    return RefreshIndicator(
      onRefresh: store.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Interactive Wish Notification & Tip Hero
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF133024), Color(0xFF1C4534), Color(0xFF275A44)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${wish.emoji} ${wish.title}',
                        style: const TextStyle(color: Color(0xFFC9E4D5), fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                    StatusBadge(
                      text: (user?.isAdmin ?? false) ? '👑 Family Admin' : '👤 Member',
                      color: const Color(0xFFFDE68A),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${wish.title}, $firstName!',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(wish.subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFFA9CBB8))),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => setState(() => _tipIdx = (_tipIdx + 1) % financialTips.length),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(22),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withAlpha(30)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '💡 Tip: ${financialTips[_tipIdx]}',
                            style: const TextStyle(color: Color(0xFFE1F0E7), fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Next ❯',
                          style: TextStyle(color: Color(0xFF8CC4A4), fontSize: 10, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF358D62)),
                      onPressed: () => showTransactionSheet(context, store, defaultType: 'expense'),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Expense'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withAlpha(70)),
                      ),
                      onPressed: () => showTransactionSheet(context, store, defaultType: 'income'),
                      icon: const Icon(Icons.south_west, size: 16),
                      label: const Text('Income'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withAlpha(70)),
                      ),
                      onPressed: () => showTransferSheet(context, store),
                      icon: const Icon(Icons.swap_horiz, size: 16),
                      label: const Text('Transfer'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withAlpha(70)),
                      ),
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
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Combined Wealth Hero Card + Month Filter
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL COMBINED HOUSEHOLD WEALTH',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF27704B), letterSpacing: 1.0),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.calendar_month, size: 14),
                      label: Text(store.selectedMonth, style: const TextStyle(fontSize: 11)),
                      onPressed: _pickMonth,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  AppFormatters.money(sum?.combinedBalance ?? 0),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Color(0xFF183627)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusBadge(text: '🏦 Banks: ${AppFormatters.money(bankTotal)}', color: AppColors.primary),
                    StatusBadge(text: '💵 Cash: ${AppFormatters.money(cashTotal)}', color: AppColors.amber),
                    StatusBadge(text: '👥 ${store.members.length} Members', color: AppColors.blue),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4 KPIs Grid
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              KpiTile(
                title: 'Monthly Income',
                value: AppFormatters.money(sum?.totalIncome ?? 0),
                subtitle: 'Month ${store.selectedMonth}',
                icon: Icons.south_west,
                color: AppColors.primary,
              ),
              KpiTile(
                title: 'Monthly Expenses',
                value: AppFormatters.money(sum?.totalExpenses ?? 0),
                subtitle: 'Transfers excluded',
                icon: Icons.north_east,
                color: AppColors.danger,
              ),
              KpiTile(
                title: 'Net Savings',
                value: AppFormatters.money(sum?.netSavings ?? 0),
                subtitle: 'Income minus Expenses',
                icon: Icons.savings_outlined,
                color: AppColors.blue,
              ),
              KpiTile(
                title: 'Transactions',
                value: '${sum?.transactionCount ?? 0}',
                subtitle: 'Entries this month',
                icon: Icons.receipt_long,
                color: AppColors.amber,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Category Expense Breakdown Chart
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Category Expense Breakdown', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                CategoryDonutChart(items: sum?.categoryBreakdown ?? []),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Individual Member Balances
          if (sum != null && sum.memberBalances.isNotEmpty) ...[
            const Text('Individual Member Balances', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            ...sum.memberBalances.map((mb) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(mb.memberName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                  Text(
                                    '${mb.relationshipLabel} · ${mb.accountCount} accounts',
                                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              AppFormatters.money(mb.totalBalance),
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.primary),
                            ),
                          ],
                        ),
                        if (mb.accounts.isNotEmpty) ...[
                          const Divider(height: 16),
                          ...mb.accounts.map((acc) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('${acc.name} (${acc.accountType.toUpperCase()})', style: const TextStyle(fontSize: 11)),
                                    Text(AppFormatters.money(acc.currentBalance), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              )),
                        ],
                      ],
                    ),
                  ),
                )),
          ],

          // Recent Transactions
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Recent Activity', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                    TextButton(
                      onPressed: () => widget.onNavigateTab(2),
                      child: const Text('View All'),
                    ),
                  ],
                ),
                if (store.transactions.isEmpty)
                  const EmptyView(icon: Icons.receipt_long_outlined, message: 'No transactions recorded yet.')
                else
                  ...store.transactions.take(5).map((tx) {
                    final isPositive = tx.transactionType == 'income' || tx.direction == 'in';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: (isPositive ? AppColors.primary : AppColors.danger).withAlpha(25),
                        child: Icon(
                          tx.transactionType == 'transfer'
                              ? Icons.swap_horiz
                              : (isPositive ? Icons.south_west : Icons.north_east),
                          color: isPositive ? AppColors.primary : AppColors.danger,
                          size: 18,
                        ),
                      ),
                      title: Text(tx.description, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        '${AppFormatters.shortDate(tx.transactionDate)} · ${tx.accountName ?? ""} · ${tx.categoryName ?? "General"}',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                      trailing: Text(
                        '${isPositive ? "+" : "−"}${AppFormatters.money(tx.amount)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isPositive ? AppColors.primary : AppColors.danger,
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
