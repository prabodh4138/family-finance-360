import 'package:flutter/material.dart';
import '../state/app_store.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';
import 'accounts_tab.dart';
import 'admin_family_tab.dart';
import 'budgets_goals_tab.dart';
import 'dashboard_tab.dart';
import 'loans_tab.dart';
import 'statement_tab.dart';
import 'transactions_tab.dart';

class HomeShell extends StatefulWidget {
  final AppStore store;
  final VoidCallback onManualUpdateCheck;
  final Future<void> Function() onLogout;

  const HomeShell({
    super.key,
    required this.store,
    required this.onManualUpdateCheck,
    required this.onLogout,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  String? _statementAccountId;

  void _navigateToTab(int idx, {String? accountIdForStatement}) {
    setState(() {
      _tabIndex = idx;
      if (accountIdForStatement != null) {
        _statementAccountId = accountIdForStatement;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final user = store.userProfile;

    final bodyScreens = [
      DashboardTab(store: store, onNavigateTab: _navigateToTab),
      StatementTab(store: store, initialAccountId: _statementAccountId),
      TransactionsTab(store: store),
      AccountsTab(
        store: store,
        onViewStatement: (accId) => _navigateToTab(1, accountIdForStatement: accId),
      ),
      LoansTab(store: store),
      BudgetsGoalsTab(store: store),
      AdminFamilyTab(
        store: store,
        onManualUpdateCheck: widget.onManualUpdateCheck,
        onLogout: widget.onLogout,
      ),
    ];

    final navBarSelected = _tabIndex < 4 ? _tabIndex : 4;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Family Finance 360',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            Text(
              '${user?.householdName ?? "Household"} · v${store.api.appVersionName}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: store.refreshAll,
            icon: store.loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.refresh),
            tooltip: 'Sync Data',
          ),
          IconButton(
            onPressed: widget.onManualUpdateCheck,
            icon: const Icon(Icons.system_update_outlined),
            tooltip: 'Check for App Updates',
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primaryDark, AppColors.primary],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Family Finance 360',
                      style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      user?.fullName ?? 'Family User',
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${user?.householdName ?? ""} · ${user?.isAdmin == true ? "Admin" : "Member"}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    _drawerItem(0, Icons.dashboard_outlined, 'Overview'),
                    _drawerItem(1, Icons.account_balance_outlined, 'Bank Statement'),
                    _drawerItem(2, Icons.receipt_long_outlined, 'Transactions'),
                    _drawerItem(3, Icons.credit_card_outlined, 'Accounts & Transfers'),
                    _drawerItem(4, Icons.handshake_outlined, 'Loans Ledger'),
                    _drawerItem(5, Icons.savings_outlined, 'Budgets & Savings Goals'),
                    _drawerItem(6, Icons.admin_panel_settings_outlined, 'Family & Admin'),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.logout, color: AppColors.danger),
                title: const Text('Sign Out', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(context);
                  widget.onLogout();
                },
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          if (store.errorMessage != null)
            MaterialBanner(
              backgroundColor: const Color(0xFFFFF1F2),
              content: Text(store.errorMessage!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              actions: [
                TextButton(
                  onPressed: store.refreshAll,
                  child: const Text('Retry'),
                ),
              ],
            ),
          if (_tabIndex >= 4)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _hubChip(4, 'Loans'),
                    const SizedBox(width: 8),
                    _hubChip(5, 'Budgets & Goals'),
                    const SizedBox(width: 8),
                    _hubChip(6, 'Family & Admin'),
                  ],
                ),
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: bodyScreens,
            ),
          ),
        ],
      ),
      floatingActionButton: (_tabIndex == 0 || _tabIndex == 2)
          ? FloatingActionButton.extended(
              onPressed: () => showTransactionSheet(context, store),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add Txn'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navBarSelected,
        onDestinationSelected: (idx) {
          if (idx < 4) {
            _navigateToTab(idx);
          } else if (_tabIndex < 4) {
            _navigateToTab(4);
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Overview'),
          NavigationDestination(icon: Icon(Icons.article_outlined), label: 'Statement'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Txns'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), label: 'Accounts'),
          NavigationDestination(icon: Icon(Icons.grid_view_outlined), label: 'Manage'),
        ],
      ),
    );
  }

  Widget _drawerItem(int index, IconData icon, String title) {
    final selected = _tabIndex == index;
    return ListTile(
      leading: Icon(icon, color: selected ? AppColors.primary : null),
      title: Text(
        title,
        style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600),
      ),
      selected: selected,
      onTap: () {
        Navigator.pop(context);
        _navigateToTab(index);
      },
    );
  }

  Widget _hubChip(int index, String label) {
    final selected = _tabIndex == index;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => _navigateToTab(index),
    );
  }
}
