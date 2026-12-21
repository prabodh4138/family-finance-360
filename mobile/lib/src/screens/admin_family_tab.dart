import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../services/platform_bridge.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/finance_sheets.dart';

class AdminFamilyTab extends StatefulWidget {
  final AppStore store;
  final VoidCallback onManualUpdateCheck;
  final VoidCallback onLogout;

  const AdminFamilyTab({
    super.key,
    required this.store,
    required this.onManualUpdateCheck,
    required this.onLogout,
  });

  @override
  State<AdminFamilyTab> createState() => _AdminFamilyTabState();
}

class _AdminFamilyTabState extends State<AdminFamilyTab> {
  bool _adminDataLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_adminDataLoaded && (widget.store.userProfile?.isAdmin ?? false)) {
      _adminDataLoaded = true;
      widget.store.loadAuditLogs();
      widget.store.loadAppReleases();
    }
  }

  Future<void> _showCreateFamilySheet() async {
    final nameCtrl = TextEditingController();
    var switchTo = true;
    var saving = false;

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
              const Text('Create Family / Household', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Family Name * (e.g. Parents Household)'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Switch workspace to new family'),
                value: switchTo,
                onChanged: (v) => setModalState(() => switchTo = v),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (nameCtrl.text.trim().isEmpty) return;
                        setModalState(() => saving = true);
                        try {
                          await widget.store.api.createFamily(nameCtrl.text, switchTo: switchTo);
                          await widget.store.refreshAll();
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) showAppMessage(context, 'Family created!');
                        } catch (e) {
                          setModalState(() => saving = false);
                          if (mounted) showAppMessage(context, e.toString(), isError: true);
                        }
                      },
                child: Text(saving ? 'Creating...' : 'Create Family'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRenameHouseholdSheet() async {
    final user = widget.store.userProfile;
    if (user == null) return;
    final nameCtrl = TextEditingController(text: user.householdName);
    final currCtrl = TextEditingController(text: user.currency);
    var saving = false;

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
              const Text('Household Settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Household Name *')),
              const SizedBox(height: 10),
              TextField(controller: currCtrl, decoration: const InputDecoration(labelText: 'Currency Code (e.g. INR)')),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (nameCtrl.text.trim().isEmpty) return;
                        setModalState(() => saving = true);
                        try {
                          await widget.store.api.updateHousehold(nameCtrl.text, currCtrl.text);
                          await widget.store.refreshAll();
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) showAppMessage(context, 'Household updated.');
                        } catch (e) {
                          setModalState(() => saving = false);
                          if (mounted) showAppMessage(context, e.toString(), isError: true);
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _resetMemberPassword(Member m) async {
    final pwdCtrl = TextEditingController();
    var saving = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Reset Password for ${m.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter a temporary password (min 8 characters). The member will be forced to change it at next login.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pwdCtrl,
                decoration: const InputDecoration(labelText: 'Temporary Password *'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (pwdCtrl.text.length < 8) {
                        showAppMessage(context, 'Minimum 8 characters required.', isError: true);
                        return;
                      }
                      setDlgState(() => saving = true);
                      try {
                        final msg = await widget.store.api.resetMemberPassword(m.id, pwdCtrl.text);
                        await widget.store.refreshAll();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) showAppMessage(context, msg);
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (mounted) showAppMessage(context, e.toString(), isError: true);
                      }
                    },
              child: Text(saving ? 'Resetting...' : 'Set Temporary Password'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _publishReleaseSheet() async {
    final curCode = widget.store.api.appVersionCode;
    final vcCtrl = TextEditingController(text: '${curCode + 1}');
    final vnCtrl = TextEditingController(text: '1.$curCode.0');
    final minCtrl = TextEditingController(text: '${curCode + 1}');
    final urlCtrl = TextEditingController(
      text: 'https://github.com/prabodh4138/family-finance-360/releases/latest/download/family-finance-360.apk',
    );
    final notesCtrl = TextEditingController();
    var isMandatory = true;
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
                const Text('Publish Android App Release', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text(
                  'Devices with older version codes will be prompted or blocked until updated.',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: vcCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Version Code *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: vnCtrl,
                        decoration: const InputDecoration(labelText: 'Version Name *'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: minCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Min Supported Version Code *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(labelText: 'APK Download URL (https://...) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Release Notes'),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mandatory Force Update', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Blocks old versions from accessing the app until updated', style: TextStyle(fontSize: 11)),
                  value: isMandatory,
                  onChanged: (v) => setModalState(() => isMandatory = v),
                ),
                if (err != null) ...[
                  Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final vc = int.tryParse(vcCtrl.text.trim());
                          final minVc = int.tryParse(minCtrl.text.trim());
                          if (vc == null || minVc == null || vnCtrl.text.trim().isEmpty || urlCtrl.text.trim().isEmpty) {
                            setModalState(() => err = 'Valid version numbers, name, and APK URL are required.');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            await widget.store.api.publishAppRelease(
                              versionCode: vc,
                              versionName: vnCtrl.text.trim(),
                              minSupportedVersionCode: minVc,
                              isMandatory: isMandatory,
                              downloadUrl: urlCtrl.text.trim(),
                              releaseNotes: notesCtrl.text.trim(),
                            );
                            await widget.store.loadAppReleases();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) showAppMessage(context, 'Android release v${vnCtrl.text.trim()} published.');
                          } catch (e) {
                            setModalState(() {
                              saving = false;
                              err = e.toString();
                            });
                          }
                        },
                  child: Text(saving ? 'Publishing...' : 'Publish Release'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _downloadBackup() async {
    try {
      final data = await widget.store.api.exportBackup();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
      final ts = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      await PlatformBridge.saveAndShareFile(
        filename: 'ff360_backup_$ts.json',
        content: jsonStr,
        mimeType: 'application/json',
      );
      if (mounted) showAppMessage(context, 'Database backup exported!');
    } catch (e) {
      if (mounted) showAppMessage(context, e.toString(), isError: true);
    }
  }

  Future<void> _restoreBackup() async {
    try {
      final raw = await PlatformBridge.pickJsonFile();
      if (raw == null || raw.isEmpty) return;
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;

      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore Database Backup?'),
          content: const Text('This replaces the current household ledger with data from the selected JSON backup file.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restore')),
          ],
        ),
      );
      if (confirm != true) return;
      final msg = await widget.store.api.restoreBackup(parsed);
      await widget.store.refreshAll();
      if (mounted) showAppMessage(context, msg);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Restore failed: $e', isError: true);
    }
  }

  Future<void> _resetDatabaseSheet() async {
    var scope = 'transactions_only';
    final confirmCtrl = TextEditingController();
    final pwdCtrl = TextEditingController();
    var resetting = false;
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
                const Text('Reset Household Database', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.danger)),
                const SizedBox(height: 6),
                const Text(
                  'A full JSON backup is automatically created and returned before reset executes.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('scope_$scope'),
                  initialValue: scope,
                  decoration: const InputDecoration(labelText: 'Reset Scope'),
                  items: const [
                    DropdownMenuItem(value: 'transactions_only', child: Text('Transactions, Loans, Budgets & Goals Only')),
                    DropdownMenuItem(value: 'full_household_reset', child: Text('Full Household Reset (Keep Admin Login)')),
                  ],
                  onChanged: (v) => setModalState(() => scope = v ?? 'transactions_only'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  decoration: const InputDecoration(labelText: 'Type RESET DATABASE to confirm *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Admin Password *'),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: resetting
                      ? null
                      : () async {
                          if (confirmCtrl.text.trim() != 'RESET DATABASE' || pwdCtrl.text.isEmpty) {
                            setModalState(() => err = 'Type RESET DATABASE exactly and enter your password.');
                            return;
                          }
                          setModalState(() {
                            resetting = true;
                            err = null;
                          });
                          try {
                            final res = await widget.store.api.resetDatabase(
                              resetScope: scope,
                              confirmText: confirmCtrl.text.trim(),
                              adminPassword: pwdCtrl.text,
                            );
                            if (res['backup'] != null) {
                              await PlatformBridge.saveAndShareFile(
                                filename: 'pre_reset_backup.json',
                                content: const JsonEncoder.withIndent('  ').convert(res['backup']),
                                mimeType: 'application/json',
                              );
                            }
                            await widget.store.refreshAll();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) showAppMessage(context, (res['message'] ?? 'Database reset complete').toString());
                          } catch (e) {
                            setModalState(() {
                              resetting = false;
                              err = e.toString();
                            });
                          }
                        },
                  child: Text(resetting ? 'Resetting...' : 'Backup & Reset Database'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showServerConfigDialog() async {
    final ctrl = TextEditingController(text: widget.store.api.baseUrl);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backend Server URL'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'API Base URL', hintText: 'https://.../api/v1'),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await widget.store.api.resetBaseUrl();
              if (ctx.mounted) Navigator.pop(ctx);
              await widget.store.refreshAll();
            },
            child: const Text('Reset Cloud'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isNotEmpty) {
                await widget.store.api.setBaseUrl(ctrl.text);
              }
              if (ctx.mounted) Navigator.pop(ctx);
              await widget.store.refreshAll();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final user = store.userProfile;
    final isAdmin = user?.isAdmin ?? false;

    return RefreshIndicator(
      onRefresh: () async {
        await store.refreshAll();
        if (isAdmin) {
          await store.loadAuditLogs();
          await store.loadAppReleases();
        }
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Household Workspace Card
          SectionCard(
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
                          Text(
                            user?.householdName ?? 'Family Household',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${user?.fullName ?? ""} · ${isAdmin ? "Family Admin" : "Family Member"} · ${user?.currency ?? "INR"}',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    if (isAdmin)
                      IconButton(
                        onPressed: _showRenameHouseholdSheet,
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Edit Household',
                      ),
                  ],
                ),
                if (isAdmin && store.families.isNotEmpty) ...[
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Families Managed by You', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      TextButton.icon(
                        onPressed: _showCreateFamilySheet,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('New Family'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: store.families.map((f) {
                      return ChoiceChip(
                        label: Text('${f.name} (${f.memberCount})'),
                        selected: f.isActiveWorkspace,
                        onSelected: (sel) async {
                          if (!f.isActiveWorkspace) {
                            await store.api.switchFamily(f.id);
                            await store.refreshAll();
                            await store.loadAuditLogs();
                          }
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Family Members Section
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Family Members', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (isAdmin)
                FilledButton.icon(
                  onPressed: () => showAddMemberSheet(context, store),
                  icon: const Icon(Icons.person_add_outlined, size: 16),
                  label: const Text('Add Member'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...store.members.map((m) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: AppColors.primary.withAlpha(28),
                            child: Text(
                              m.name.isNotEmpty ? m.name[0].toUpperCase() : 'F',
                              style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                Text(
                                  '${m.relationshipLabel}${m.email != null ? " · ${m.email}" : ""}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                          StatusBadge(
                            text: m.role.toUpperCase(),
                            color: m.role == 'admin' ? AppColors.primary : AppColors.blue,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${m.accountCount} accounts · ${AppFormatters.money(m.totalBalance)}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          StatusBadge(
                            text: m.canLogin ? 'LOGIN ENABLED' : 'NO LOGIN',
                            color: m.canLogin ? AppColors.primary : AppColors.muted,
                          ),
                        ],
                      ),
                      if (isAdmin) ...[
                        const Divider(height: 16),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (m.canLogin)
                              OutlinedButton.icon(
                                onPressed: () => _resetMemberPassword(m),
                                icon: const Icon(Icons.key_outlined, size: 15),
                                label: const Text('Reset Password'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  final nextRole = m.role == 'admin' ? 'member' : 'admin';
                                  await store.api.updateMember(m.id, role: nextRole);
                                  await store.refreshAll();
                                } catch (e) {
                                  if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                                }
                              },
                              icon: const Icon(Icons.admin_panel_settings_outlined, size: 15),
                              label: Text(m.role == 'admin' ? 'Set Member' : 'Make Admin'),
                            ),
                            if (m.role != 'admin')
                              TextButton.icon(
                                onPressed: () async {
                                  try {
                                    await store.api.deleteMember(m.id);
                                    await store.refreshAll();
                                  } catch (e) {
                                    if (context.mounted) showAppMessage(context, e.toString(), isError: true);
                                  }
                                },
                                icon: const Icon(Icons.delete_outline, size: 15, color: AppColors.danger),
                                label: const Text('Remove', style: TextStyle(color: AppColors.danger)),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              )),

          if (isAdmin) ...[
            const SizedBox(height: 16),
            // Android App Releases Manager
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          '📱 Android Releases & Updates',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _publishReleaseSheet,
                        icon: const Icon(Icons.publish_outlined, size: 16),
                        label: const Text('Publish'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Current device build: v${store.api.appVersionName} (code ${store.api.appVersionCode})',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                  const SizedBox(height: 10),
                  if (store.appReleases.isEmpty)
                    const Text(
                      'No Android releases published yet. Publish one so older app installs prompt/force users to upgrade.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    )
                  else
                    ...store.appReleases.map((rel) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'v${rel.versionName} (Code ${rel.versionCode}) · Min ${rel.minSupportedVersionCode}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${rel.isMandatory ? "Mandatory" : "Optional"} · ${rel.releaseNotes ?? rel.downloadUrl}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: rel.isActive
                              ? TextButton(
                                  onPressed: () async {
                                    await store.api.deactivateAppRelease(rel.id);
                                    await store.loadAppReleases();
                                  },
                                  child: const Text('Deactivate', style: TextStyle(color: AppColors.danger, fontSize: 11)),
                                )
                              : const StatusBadge(text: 'INACTIVE', color: AppColors.muted),
                        )),
                ],
              ),
            ),

            const SizedBox(height: 14),
            // Admin Database Controls
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Database Backup & Reset Controls', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text(
                    'Download full JSON backups, restore from backup files, or safely reset ledger data.',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _downloadBackup,
                        icon: const Icon(Icons.download_outlined, size: 16),
                        label: const Text('Download Backup'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _restoreBackup,
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('Restore Backup'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: _resetDatabaseSheet,
                        icon: const Icon(Icons.restart_alt, size: 16),
                        label: const Text('Reset DB'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            // Audit Logs
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Recent Audit Logs', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      TextButton(
                        onPressed: store.loadAuditLogs,
                        child: const Text('Refresh'),
                      ),
                    ],
                  ),
                  if (store.auditLogs.isEmpty)
                    const Text('No audit entries loaded.', style: TextStyle(fontSize: 12, color: AppColors.muted))
                  else
                    ...store.auditLogs.take(15).map((log) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${log.action.toUpperCase()} · ${log.entityType}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${AppFormatters.dateTimeLabel(log.createdAt)} · ${log.actorName ?? log.actorUserId}${log.details != null ? " — ${log.details}" : ""}',
                                style: const TextStyle(fontSize: 11, color: AppColors.muted),
                              ),
                            ],
                          ),
                        )),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          // App Settings & Account Sign-Out
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('App Version & Connection', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Version ${store.api.appVersionName} (Build ${store.api.appVersionCode})\nServer: ${store.api.baseUrl}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.onManualUpdateCheck,
                      icon: const Icon(Icons.system_update, size: 16),
                      label: const Text('Check for Updates'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showServerConfigDialog,
                      icon: const Icon(Icons.dns_outlined, size: 16),
                      label: const Text('Server URL'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                      onPressed: widget.onLogout,
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Sign Out'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
