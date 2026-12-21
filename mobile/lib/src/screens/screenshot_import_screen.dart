import 'package:flutter/material.dart';
import '../services/platform_bridge.dart';
import '../services/screenshot_parser.dart';
import '../state/app_store.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

class ScreenshotImportScreen extends StatefulWidget {
  final AppStore store;
  final OcrScanResult? initialScan;

  const ScreenshotImportScreen({
    super.key,
    required this.store,
    this.initialScan,
  });

  @override
  State<ScreenshotImportScreen> createState() => _ScreenshotImportScreenState();
}

class _ScreenshotImportScreenState extends State<ScreenshotImportScreen> {
  OcrScanResult? _lastScan;
  String? _lastPastedText;
  DateTime _referenceDate = DateTime.now();
  List<ParsedTransactionDraft> _drafts = [];

  String _defaultAccountId = '';
  String _defaultMemberId = '';
  bool _scanning = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.store.accounts.isNotEmpty) {
      _defaultAccountId = widget.store.accounts.first.id;
      final ownerId = widget.store.accounts.first.memberId;
      if (ownerId != null && ownerId.isNotEmpty) {
        _defaultMemberId = ownerId;
      }
    }
    if (widget.initialScan != null) {
      _applyScan(widget.initialScan!);
    }
  }

  void _applyDefaultsToDrafts(List<ParsedTransactionDraft> items) {
    for (final item in items) {
      item.accountId ??= _defaultAccountId;
      item.memberId ??= _defaultMemberId;
      item.categoryId ??= _pickDefaultCategoryId(item.transactionType, item.description);
    }
  }

  String _pickDefaultCategoryId(String txType, String description) {
    final matching = widget.store.categories.where((c) => c.transactionType == txType).toList();
    if (matching.isEmpty) return '';
    final lowDesc = description.toLowerCase();
    for (final c in matching) {
      final lowCat = c.name.toLowerCase();
      if ((lowDesc.contains('salary') && lowCat.contains('salary')) ||
          (lowDesc.contains('sekura') && lowCat.contains('sekura')) ||
          (lowDesc.contains('office') && lowCat.contains('office')) ||
          (lowDesc.contains('food') && lowCat.contains('food')) ||
          (lowDesc.contains('fuel') && lowCat.contains('transport'))) {
        return c.id;
      }
    }
    final fallbackOther = matching.where((c) => c.name.toLowerCase().contains('other')).toList();
    return fallbackOther.isNotEmpty ? fallbackOther.first.id : matching.first.id;
  }

  void _applyScan(OcrScanResult scan) {
    _lastScan = scan;
    _lastPastedText = null;
    final parsed = ScreenshotParser.parseOcrResult(scan, referenceDate: _referenceDate);
    _applyDefaultsToDrafts(parsed.items);
    setState(() {
      _referenceDate = parsed.anchorDate;
      _drafts = parsed.items;
    });
  }

  void _reparseWithNewReferenceDate(DateTime nextDate) {
    setState(() => _referenceDate = nextDate);
    if (_lastScan != null) {
      final reparsed = ScreenshotParser.parseOcrResult(_lastScan!, referenceDate: nextDate);
      _applyDefaultsToDrafts(reparsed.items);
      setState(() => _drafts = reparsed.items);
    } else if (_lastPastedText != null) {
      final reparsed = ScreenshotParser.parsePlainText(_lastPastedText!, referenceDate: nextDate);
      _applyDefaultsToDrafts(reparsed.items);
      setState(() => _drafts = reparsed.items);
    }
  }

  Future<void> _pickScreenshot() async {
    setState(() => _scanning = true);
    try {
      final res = await PlatformBridge.pickAndScanScreenshot();
      if (!mounted) return;
      if (res == null) {
        setState(() => _scanning = false);
        return;
      }
      _applyScan(res);
      if (_drafts.isEmpty) {
        showAppMessage(
          context,
          'No transactions detected automatically. Try pasting the text or picking a clearer screenshot.',
          isError: true,
        );
      } else {
        showAppMessage(context, 'Extracted ${_drafts.length} transaction(s) date-wise!');
      }
    } catch (e) {
      if (mounted) showAppMessage(context, 'Scan error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _showPasteTextDialog() async {
    final ctrl = TextEditingController(text: _lastPastedText ?? (_lastScan?.fullText ?? ''));
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste UPI / Bank Text'),
        content: TextField(
          controller: ctrl,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Paste PhonePe / GPay / Bank statement text here...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final raw = ctrl.text.trim();
              if (raw.isEmpty) return;
              _lastScan = null;
              _lastPastedText = raw;
              final res = ScreenshotParser.parsePlainText(raw, referenceDate: _referenceDate);
              _applyDefaultsToDrafts(res.items);
              Navigator.pop(ctx);
              setState(() => _drafts = res.items);
            },
            child: const Text('Extract Transactions'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickBaseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _referenceDate,
      firstDate: DateTime(2018),
      lastDate: DateTime(2040),
    );
    if (picked != null) {
      _reparseWithNewReferenceDate(
        DateTime(picked.year, picked.month, picked.day, _referenceDate.hour, _referenceDate.minute),
      );
    }
  }

  Future<void> _pickGroupDate(String dateKey, DateTime current) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2018),
      lastDate: DateTime(2040),
    );
    if (picked != null) {
      setState(() {
        for (final item in _drafts) {
          if (item.dateKey == dateKey) {
            item.date = DateTime(picked.year, picked.month, picked.day, item.date.hour, item.date.minute);
          }
        }
      });
    }
  }

  Future<void> _createInlineCategory(ParsedTransactionDraft item) async {
    final nameCtrl = TextEditingController();
    var creating = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('New ${item.transactionType == 'income' ? 'Income' : 'Expense'} Category'),
          content: TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(labelText: 'Category Name * (e.g. Office (Sekura))'),
            autofocus: true,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: creating
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().length < 2) return;
                      setDlgState(() => creating = true);
                      try {
                        final created = await widget.store.api.addCategory(
                          nameCtrl.text.trim(),
                          item.transactionType,
                        );
                        await widget.store.refreshAll();
                        setState(() => item.categoryId = created.id);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDlgState(() => creating = false);
                        if (mounted) showAppMessage(context, e.toString(), isError: true);
                      }
                    },
              child: Text(creating ? 'Adding...' : 'Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveBatch() async {
    final chosen = _drafts.where((d) => d.selected).toList();
    if (chosen.isEmpty) {
      showAppMessage(context, 'Select at least one transaction to import.', isError: true);
      return;
    }
    for (final d in chosen) {
      if (d.accountId == null || d.accountId!.isEmpty) {
        showAppMessage(context, 'Please choose an Account for every selected transaction.', isError: true);
        return;
      }
      if (d.amount <= 0) {
        showAppMessage(context, 'Amount must be greater than 0 for "${d.description}".', isError: true);
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final payload = chosen.asMap().entries.map((entry) {
        final idx = entry.key;
        final d = entry.value;
        return {
          'account_id': d.accountId,
          'member_id': (d.memberId != null && d.memberId!.isNotEmpty) ? d.memberId : null,
          'category_id': (d.categoryId != null && d.categoryId!.isNotEmpty) ? d.categoryId : null,
          'transaction_type': d.transactionType,
          'amount': d.amount.toStringAsFixed(2),
          'description': d.description.trim().isEmpty ? 'UPI Transaction' : d.description.trim(),
          'transaction_date': d.date.toUtc().toIso8601String(),
          'client_request_id': 'scr_${nowMs}_$idx',
        };
      }).toList();

      final savedCount = await widget.store.api.addTransactionsBatch(payload);
      await widget.store.refreshAll();
      if (!mounted) return;
      showAppMessage(context, 'Imported $savedCount date-wise transaction(s) successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showAppMessage(context, e.toString(), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final selectedItems = _drafts.where((d) => d.selected).toList();
    final totalSelectedExp = selectedItems
        .where((d) => d.transactionType == 'expense')
        .fold<double>(0.0, (s, d) => s + d.amount);
    final totalSelectedInc = selectedItems
        .where((d) => d.transactionType == 'income')
        .fold<double>(0.0, (s, d) => s + d.amount);

    // Group drafts cleanly by calendar date descending
    final grouped = <String, List<ParsedTransactionDraft>>{};
    final sortedDrafts = [..._drafts]..sort((a, b) => b.date.compareTo(a.date));
    for (final d in sortedDrafts) {
      grouped.putIfAbsent(d.dateKey, () => []).add(d);
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        title: const Text('Scan Screenshot (Date-Wise)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            onPressed: _showPasteTextDialog,
            icon: const Icon(Icons.paste),
            tooltip: 'Paste UPI / SMS Text',
          ),
        ],
      ),
      body: Column(
        children: [
          // Top controls bar: Pick screenshot + Base Screenshot Date + Default Account
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _scanning ? null : _pickScreenshot,
                        icon: _scanning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.photo_library_outlined, size: 18),
                        label: Text(_scanning ? 'Scanning OCR...' : 'Pick Screenshot'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _pickBaseDate,
                      icon: const Icon(Icons.calendar_today, size: 15),
                      label: Text('Taken: ${AppFormatters.shortDate(_referenceDate.toIso8601String())}'),
                    ),
                  ],
                ),
                if (store.accounts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('def_acc_$_defaultAccountId'),
                          initialValue: _defaultAccountId.isEmpty ? null : _defaultAccountId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Default Account', isDense: true),
                          items: store.accounts
                              .map((a) => DropdownMenuItem(
                                    value: a.id,
                                    child: Text('${a.name} (${AppFormatters.money(a.currentBalance)})', overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            final acc = store.accounts.firstWhere((a) => a.id == v);
                            setState(() {
                              _defaultAccountId = v;
                              _defaultMemberId = acc.memberId ?? '';
                              for (final d in _drafts) {
                                d.accountId = v;
                                d.memberId = acc.memberId ?? '';
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('def_mem_$_defaultMemberId'),
                          initialValue: _defaultMemberId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Default Member', isDense: true),
                          items: [
                            const DropdownMenuItem(value: '', child: Text('Household / Shared')),
                            ...store.members.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))),
                          ],
                          onChanged: (v) {
                            setState(() {
                              _defaultMemberId = v ?? '';
                              for (final d in _drafts) {
                                d.memberId = _defaultMemberId;
                              }
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _drafts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: SectionCard(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.document_scanner_outlined, size: 48, color: AppColors.primary),
                            const SizedBox(height: 12),
                            const Text(
                              'Import Date-Wise Transactions from Screenshot',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Pick any PhonePe, Google Pay, Paytm, or bank statement screenshot. Family Finance 360 extracts every amount date-wise and prompts you to confirm whether each item is Expense or Income before saving.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.45),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _scanning ? null : _pickScreenshot,
                              icon: const Icon(Icons.add_photo_alternate_outlined),
                              label: const Text('Select Payment Screenshot'),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: _showPasteTextDialog,
                              icon: const Icon(Icons.content_paste),
                              label: const Text('Or Paste UPI / Bank SMS Text'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      for (final entry in grouped.entries) ...[
                        _buildDateGroupHeader(entry.key, entry.value),
                        const SizedBox(height: 8),
                        for (final item in entry.value) ...[
                          _buildDraftPromptCard(item),
                          const SizedBox(height: 10),
                        ],
                      ],
                      const SizedBox(height: 80),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _drafts.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.cardBorder)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${selectedItems.length} of ${_drafts.length} selected',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'Out: ${AppFormatters.money(totalSelectedExp)}  ·  In: ${AppFormatters.money(totalSelectedInc)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: (_saving || selectedItems.isEmpty) ? null : _saveBatch,
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(_saving ? 'Saving Transactions...' : 'Save ${selectedItems.length} Selected Transactions'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildDateGroupHeader(String dateKey, List<ParsedTransactionDraft> items) {
    final firstDate = items.first.date;
    final dayExpense = items
        .where((i) => i.selected && i.transactionType == 'expense')
        .fold<double>(0.0, (s, i) => s + i.amount);
    final dayIncome = items
        .where((i) => i.selected && i.transactionType == 'income')
        .fold<double>(0.0, (s, i) => s + i.amount);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primaryDark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month, color: Colors.white, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppFormatters.shortDate(firstDate.toIso8601String()),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                ),
                Text(
                  '${items.length} item(s) · Exp: ${AppFormatters.money(dayExpense)} · Inc: ${AppFormatters.money(dayIncome)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _pickGroupDate(dateKey, firstDate),
            child: const Text('Change Date', style: TextStyle(color: Color(0xFF9EE0BC), fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _buildDraftPromptCard(ParsedTransactionDraft item) {
    final store = widget.store;
    final catsForType = store.categories.where((c) => c.transactionType == item.transactionType).toList();
    final validCatIds = catsForType.map((c) => c.id).toList();
    if (!validCatIds.contains(item.categoryId)) {
      item.categoryId = validCatIds.isNotEmpty ? validCatIds.first : '';
    }

    return SectionCard(
      padding: const EdgeInsets.all(12),
      borderColor: item.selected ? AppColors.primary.withAlpha(110) : AppColors.cardBorder,
      child: Opacity(
        opacity: item.selected ? 1.0 : 0.55,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: item.selected,
                  onChanged: (v) => setState(() => item.selected = v ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.description,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${item.dateRaw} · Detected: ${item.detectedSignal}',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                Text(
                  AppFormatters.money(item.amount),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: item.transactionType == 'income' ? AppColors.primary : AppColors.danger,
                  ),
                ),
              ],
            ),
            const Divider(height: 14),
            // Explicit user prompt: Which type of transaction?
            Row(
              children: [
                const Text(
                  'Transaction Type:',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Expense'),
                  selected: item.transactionType == 'expense',
                  selectedColor: AppColors.danger.withAlpha(35),
                  onSelected: (_) {
                    setState(() {
                      item.transactionType = 'expense';
                      item.categoryId = _pickDefaultCategoryId('expense', item.description);
                    });
                  },
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Income'),
                  selected: item.transactionType == 'income',
                  selectedColor: AppColors.primary.withAlpha(40),
                  onSelected: (_) {
                    setState(() {
                      item.transactionType = 'income';
                      item.categoryId = _pickDefaultCategoryId('income', item.description);
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    key: ValueKey('desc_${item.id}'),
                    initialValue: item.description,
                    decoration: const InputDecoration(labelText: 'Description', isDense: true),
                    onChanged: (v) => item.description = v,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('amt_${item.id}'),
                    initialValue: item.amount.toStringAsFixed(2),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount (₹)', isDense: true),
                    onChanged: (v) {
                      final parsed = double.tryParse(v);
                      if (parsed != null && parsed > 0) item.amount = parsed;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('cat_${item.id}_${item.transactionType}_${item.categoryId}'),
                    initialValue: (item.categoryId != null && item.categoryId!.isNotEmpty) ? item.categoryId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category', isDense: true),
                    items: catsForType
                        .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() => item.categoryId = v ?? ''),
                  ),
                ),
                IconButton(
                  onPressed: () => _createInlineCategory(item),
                  icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  tooltip: 'Add New Category',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('acc_${item.id}_${item.accountId}'),
                    initialValue: (item.accountId != null && item.accountId!.isNotEmpty) ? item.accountId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Account', isDense: true),
                    items: store.accounts
                        .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() => item.accountId = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: item.date,
                      firstDate: DateTime(2018),
                      lastDate: DateTime(2040),
                    );
                    if (picked != null) {
                      setState(() {
                        item.date = DateTime(picked.year, picked.month, picked.day, item.date.hour, item.date.minute);
                      });
                    }
                  },
                  icon: const Icon(Icons.edit_calendar, size: 14),
                  label: Text(AppFormatters.shortDate(item.date.toIso8601String()), style: const TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
