import 'package:flutter/material.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';

class AccountsTab extends StatelessWidget {
  final AppStore store;
  final void Function(String accountId) onViewStatement;

  const AccountsTab({
    super.key,
    required this.store,
    required this.onViewStatement,
  });

  @override
  Widget build(BuildContext context) {
    final isAdmin = store.userProfile?.isAdmin ?? false;

    return RefreshIndicator(
      onRefresh: store.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showTransferSheet(context, store),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Transfer Funds'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  onPressed: () => showAccountSheet(context, store),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Account'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (store.accounts.isEmpty)
            const EmptyView(icon: Icons.credit_card_outlined, message: 'No household accounts created yet.')
          else
            ...store.accounts.map((acc) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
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
                                  Text(acc.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${acc.accountType.toUpperCase()} · ${acc.memberName ?? "Joint / Family"}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            const StatusBadge(text: 'Active', color: AppColors.primary),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Opening balance', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            Text(AppFormatters.money(acc.openingBalance), style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Available Balance', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            Text(
                              AppFormatters.money(acc.currentBalance),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.primary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => onViewStatement(acc.id),
                                icon: const Icon(Icons.menu_book, size: 15),
                                label: const Text('Statement', style: TextStyle(fontSize: 12)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => showTransferSheet(context, store, fromAccountId: acc.id),
                                icon: const Icon(Icons.swap_horiz, size: 15),
                                label: const Text('Transfer', style: TextStyle(fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                        if (isAdmin) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextButton.icon(
                                  onPressed: () => showAccountSheet(context, store, editing: acc),
                                  icon: const Icon(Icons.edit, size: 15),
                                  label: const Text('Edit / Reassign Owner', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Deactivate Account',
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Deactivate Account'),
                                      content: Text('Deactivate "${acc.name}"?'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                        FilledButton(
                                          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('Deactivate'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    try {
                                      await store.api.deleteAccount(acc.id);
                                      await store.refreshAll();
                                      if (context.mounted) showAppMessage(context, 'Account deactivated.');
                                    } catch (e) {
                                      if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                                    }
                                  }
                                },
                                icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                )),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
