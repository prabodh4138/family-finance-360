import '../utils/formatters.dart';
import 'platform_bridge.dart';

class ParsedTransactionDraft {
  final String id;
  bool selected;
  String transactionType; // 'expense' or 'income'
  double amount;
  String description;
  DateTime date;
  String dateRaw;
  String detectedSignal;
  String? accountId;
  String? memberId;
  String? categoryId;

  ParsedTransactionDraft({
    required this.id,
    this.selected = true,
    required this.transactionType,
    required this.amount,
    required this.description,
    required this.date,
    required this.dateRaw,
    required this.detectedSignal,
    this.accountId,
    this.memberId,
    this.categoryId,
  });

  String get dateKey => AppFormatters.ymd(date);
}

class ParsedScreenshotResult {
  final DateTime anchorDate;
  final List<ParsedTransactionDraft> items;

  const ParsedScreenshotResult({
    required this.anchorDate,
    required this.items,
  });
}

class ScreenshotParser {
  static final RegExp _actionPrefixRx = RegExp(
    r'^(paid to|received from|money sent to|sent to|payment to|refund from|cashback from|transfer to|paid for|recharged|bill paid|added to|autopay\b)',
    caseSensitive: false,
  );

  static final RegExp _noiseLineRx = RegExp(
    r'^(history|search|filters?|home|alerts|view all|download statement|all filters|transactions?|recent|5g|4g|volte|lte\+?)$',
    caseSensitive: false,
  );

  static final RegExp _rightMetaRx = RegExp(
    r'^(debited from|credited to|paid via|received in|upi|failed|pending|processing)$',
    caseSensitive: false,
  );

  static final RegExp _clockRx = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$');

  static final RegExp _currencyAmountRx = RegExp(
    r'([+-])?\s*(?:₹|Rs\.?|INR|र|F(?=\d))\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _bareAmountRx = RegExp(
    r'^([+-])?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)$',
  );

  static final RegExp _relHoursRx = RegExp(
    r'(\d+)\s*(?:hr|hrs|hour|hours)\s*ago',
    caseSensitive: false,
  );
  static final RegExp _relMinsRx = RegExp(
    r'(\d+)\s*(?:min|mins|minute|minutes|sec|secs|second|seconds)\s*ago',
    caseSensitive: false,
  );
  static final RegExp _relDaysRx = RegExp(
    r'(\d+)\s*(?:day|days)\s*ago',
    caseSensitive: false,
  );
  static final RegExp _dayMonthRx = RegExp(
    r'\b(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*(?:\s*,?\s*(\d{2,4}))?\b',
    caseSensitive: false,
  );
  static final RegExp _numericDateRx = RegExp(
    r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b',
  );

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'sept': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static DateTime _resolveAnchor(List<OcrLine> lines, double imageHeight, DateTime? referenceDate) {
    final base = referenceDate ?? DateTime.now();
    for (final line in lines) {
      if (line.top <= imageHeight * 0.08) {
        final m = _clockRx.firstMatch(line.text.trim());
        if (m != null) {
          final hh = int.parse(m.group(1)!);
          final mm = int.parse(m.group(2)!);
          return DateTime(base.year, base.month, base.day, hh, mm);
        }
      }
    }
    return base;
  }

  static DateTime? _parseDate(String text, DateTime anchor) {
    final t = text.trim();
    if (t.isEmpty) return null;

    if (RegExp(r'\bjust now\b', caseSensitive: false).hasMatch(t)) {
      return anchor;
    }
    final minMatch = _relMinsRx.firstMatch(t);
    if (minMatch != null) {
      final mins = int.tryParse(minMatch.group(1)!) ?? 0;
      return anchor.subtract(Duration(minutes: mins));
    }
    final hrMatch = _relHoursRx.firstMatch(t);
    if (hrMatch != null) {
      final hrs = int.tryParse(hrMatch.group(1)!) ?? 0;
      return anchor.subtract(Duration(hours: hrs));
    }
    final dayMatch = _relDaysRx.firstMatch(t);
    if (dayMatch != null) {
      final days = int.tryParse(dayMatch.group(1)!) ?? 0;
      final d = anchor.subtract(Duration(days: days));
      return DateTime(d.year, d.month, d.day, 12, 0);
    }
    if (RegExp(r'\byesterday\b', caseSensitive: false).hasMatch(t)) {
      final d = anchor.subtract(const Duration(days: 1));
      return DateTime(d.year, d.month, d.day, 12, 0);
    }
    if (RegExp(r'\btoday\b', caseSensitive: false).hasMatch(t)) {
      return DateTime(anchor.year, anchor.month, anchor.day, anchor.hour, anchor.minute);
    }

    final dm = _dayMonthRx.firstMatch(t);
    if (dm != null) {
      final day = int.tryParse(dm.group(1)!) ?? 1;
      final monKey = dm.group(2)!.toLowerCase();
      final mon = _monthMap[monKey];
      if (mon != null && day >= 1 && day <= 31) {
        var year = anchor.year;
        if (dm.group(3) != null) {
          final rawY = int.tryParse(dm.group(3)!) ?? year;
          year = rawY < 100 ? (2000 + rawY) : rawY;
        } else {
          final candidate = DateTime(year, mon, day, 12, 0);
          if (candidate.isAfter(anchor.add(const Duration(days: 2)))) {
            year -= 1;
          }
        }
        return DateTime(year, mon, day, 12, 0);
      }
    }

    final nd = _numericDateRx.firstMatch(t);
    if (nd != null) {
      final d = int.tryParse(nd.group(1)!) ?? 1;
      final m = int.tryParse(nd.group(2)!) ?? 1;
      final rawY = int.tryParse(nd.group(3)!) ?? anchor.year;
      final y = rawY < 100 ? (2000 + rawY) : rawY;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d, 12, 0);
      }
    }
    return null;
  }

  static ({double amount, bool? isCredit})? _extractAmount(String text, {bool allowBare = false}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final m = _currencyAmountRx.firstMatch(trimmed);
    if (m != null) {
      final sign = m.group(1);
      final cleaned = m.group(2)!.replaceAll(',', '');
      final val = double.tryParse(cleaned);
      if (val != null && val > 0 && val <= 100000000) {
        bool? credit;
        if (sign == '+') credit = true;
        if (sign == '-') credit = false;
        return (amount: val, isCredit: credit);
      }
    }

    if (allowBare) {
      final bm = _bareAmountRx.firstMatch(trimmed);
      if (bm != null) {
        final sign = bm.group(1);
        final cleaned = bm.group(2)!.replaceAll(',', '');
        final val = double.tryParse(cleaned);
        if (val != null && val > 0 && val <= 10000000) {
          bool? credit;
          if (sign == '+') credit = true;
          if (sign == '-') credit = false;
          return (amount: val, isCredit: credit);
        }
      }
    }
    return null;
  }

  static ParsedScreenshotResult parseOcrResult(
    OcrScanResult scan, {
    DateTime? referenceDate,
  }) {
    final anchor = _resolveAnchor(scan.lines, scan.imageHeight, referenceDate);
    final w = scan.imageWidth > 0 ? scan.imageWidth : 1080.0;
    final h = scan.imageHeight > 0 ? scan.imageHeight : 2400.0;

    final contentLines = scan.lines.where((l) {
      final txt = l.text.trim();
      if (txt.isEmpty) return false;
      if (l.top < h * 0.12 || l.bottom > h * 0.89) return false;
      if (_noiseLineRx.hasMatch(txt)) return false;
      if (_clockRx.hasMatch(txt)) return false;
      return true;
    }).toList();

    if (contentLines.isEmpty) {
      return ParsedScreenshotResult(anchorDate: anchor, items: const []);
    }

    final avgHeight = contentLines.fold<double>(0.0, (s, l) => s + (l.height > 0 ? l.height : 32.0)) /
        contentLines.length;

    final leftLines = <OcrLine>[];
    final rightLines = <OcrLine>[];

    for (final line in contentLines) {
      final txt = line.text.trim();
      final isRightMeta = _rightMetaRx.hasMatch(txt);
      final hasRightAmount = _extractAmount(txt, allowBare: line.left >= w * 0.52) != null;
      if (line.left >= w * 0.54 || isRightMeta || (hasRightAmount && line.centerX >= w * 0.62)) {
        rightLines.add(line);
      } else {
        leftLines.add(line);
      }
    }

    leftLines.sort((a, b) => a.top.compareTo(b.top));
    rightLines.sort((a, b) => a.top.compareTo(b.top));

    if (leftLines.isEmpty) {
      return ParsedScreenshotResult(
        anchorDate: anchor,
        items: parsePlainText(scan.fullText, referenceDate: anchor).items,
      );
    }

    // Group left-column lines into individual transaction rows
    final clusters = <List<OcrLine>>[];
    var current = <OcrLine>[];
    for (final line in leftLines) {
      final txt = line.text.trim();
      if (current.isEmpty) {
        current.add(line);
        continue;
      }
      final prev = current.last;
      final prevWasDate = _parseDate(prev.text, anchor) != null;
      final startsWithAction = _actionPrefixRx.hasMatch(txt);
      final largeGap = (line.top - prev.bottom) > (avgHeight * 2.2);

      if (prevWasDate || startsWithAction || largeGap) {
        clusters.add(current);
        current = [line];
      } else {
        current.add(line);
      }
    }
    if (current.isNotEmpty) {
      clusters.add(current);
    }

    // Match each right-column line to its closest vertical transaction row cluster
    final assignedRight = List.generate(clusters.length, (_) => <OcrLine>[]);
    for (final rLine in rightLines) {
      var bestIdx = -1;
      var bestDist = double.infinity;
      for (var i = 0; i < clusters.length; i++) {
        final top = clusters[i].first.top;
        final bottom = clusters[i].last.bottom;
        final mid = (top + bottom) / 2.0;
        if (rLine.centerY >= top - avgHeight * 1.6 && rLine.centerY <= bottom + avgHeight * 1.6) {
          final d = (rLine.centerY - mid).abs();
          if (d < bestDist) {
            bestDist = d;
            bestIdx = i;
          }
        }
      }
      if (bestIdx >= 0) {
        assignedRight[bestIdx].add(rLine);
      }
    }

    final drafts = <ParsedTransactionDraft>[];
    for (var i = 0; i < clusters.length; i++) {
      final draft = _buildDraftFromCluster(
        index: i,
        leftCluster: clusters[i],
        rightCluster: assignedRight[i],
        anchor: anchor,
      );
      if (draft != null) {
        drafts.add(draft);
      }
    }

    if (drafts.isEmpty && scan.fullText.trim().isNotEmpty) {
      return parsePlainText(scan.fullText, referenceDate: anchor);
    }

    return ParsedScreenshotResult(anchorDate: anchor, items: drafts);
  }

  static ParsedTransactionDraft? _buildDraftFromCluster({
    required int index,
    required List<OcrLine> leftCluster,
    required List<OcrLine> rightCluster,
    required DateTime anchor,
  }) {
    double? amount;
    bool? signCredit;

    for (final r in rightCluster) {
      final parsed = _extractAmount(r.text, allowBare: true);
      if (parsed != null) {
        amount = parsed.amount;
        signCredit ??= parsed.isCredit;
        break;
      }
    }
    if (amount == null) {
      for (final l in leftCluster) {
        final parsed = _extractAmount(l.text, allowBare: false);
        if (parsed != null) {
          amount = parsed.amount;
          signCredit ??= parsed.isCredit;
          break;
        }
      }
    }
    if (amount == null || amount <= 0) return null;

    DateTime? txDate;
    var dateRaw = '';
    final descParts = <String>[];

    for (final l in leftCluster) {
      final t = l.text.trim();
      final d = _parseDate(t, anchor);
      if (d != null && txDate == null) {
        txDate = d;
        dateRaw = t;
        continue;
      }
      // Remove embedded currency substring if line came from single-column paste
      final stripped = t.replaceAll(_currencyAmountRx, '').trim();
      if (stripped.isNotEmpty && !_rightMetaRx.hasMatch(stripped)) {
        descParts.add(stripped);
      }
    }

    final joinedAll = [...leftCluster.map((e) => e.text), ...rightCluster.map((e) => e.text)]
        .join(' ')
        .toLowerCase();

    var txType = 'expense';
    var signal = 'Debited / Paid';
    if (signCredit == true ||
        joinedAll.contains('credited') ||
        joinedAll.contains('received from') ||
        joinedAll.contains('refund from') ||
        joinedAll.contains('cashback')) {
      txType = 'income';
      signal = signCredit == true ? 'Credited (+₹)' : 'Received / Credited';
    } else if (signCredit == false ||
        joinedAll.contains('debited') ||
        joinedAll.contains('paid to') ||
        joinedAll.contains('sent to')) {
      txType = 'expense';
      signal = 'Paid / Debited';
    }

    var description = descParts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (description.length < 2) {
      description = txType == 'income' ? 'UPI Receipt' : 'UPI Payment';
    }
    if (description.length > 220) {
      description = description.substring(0, 220);
    }

    return ParsedTransactionDraft(
      id: 'draft_${index}_${DateTime.now().microsecondsSinceEpoch}',
      transactionType: txType,
      amount: amount,
      description: description,
      date: txDate ?? anchor,
      dateRaw: dateRaw.isEmpty ? 'Today' : dateRaw,
      detectedSignal: signal,
    );
  }

  /// Parses pasted UPI history / bank SMS / multi-line OCR text cleanly.
  static ParsedScreenshotResult parsePlainText(
    String rawText, {
    DateTime? referenceDate,
  }) {
    final anchor = referenceDate ?? DateTime.now();
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !_noiseLineRx.hasMatch(e))
        .toList();

    final drafts = <ParsedTransactionDraft>[];
    var buf = <String>[];

    void flushBuf(int idx) {
      if (buf.isEmpty) return;
      final joined = buf.join(' ');
      final amtInfo = _extractAmount(joined, allowBare: false);
      if (amtInfo != null) {
        DateTime? parsedDate;
        var dateRaw = '';
        final descParts = <String>[];
        for (final piece in buf) {
          final d = _parseDate(piece, anchor);
          if (d != null && parsedDate == null) {
            parsedDate = d;
            dateRaw = piece;
            continue;
          }
          if (_rightMetaRx.hasMatch(piece)) continue;
          final cleaned = piece.replaceAll(_currencyAmountRx, '').trim();
          if (cleaned.isNotEmpty) descParts.add(cleaned);
        }
        final low = joined.toLowerCase();
        final isIncome = amtInfo.isCredit == true ||
            low.contains('credited') ||
            low.contains('received from') ||
            low.contains('refund from') ||
            low.contains('cashback');
        var desc = descParts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (desc.length < 2) {
          desc = isIncome ? 'UPI Credit' : 'UPI Debit';
        }
        if (desc.length > 220) desc = desc.substring(0, 220);

        drafts.add(ParsedTransactionDraft(
          id: 'txt_${idx}_${DateTime.now().microsecondsSinceEpoch}',
          transactionType: isIncome ? 'income' : 'expense',
          amount: amtInfo.amount,
          description: desc,
          date: parsedDate ?? anchor,
          dateRaw: dateRaw.isEmpty ? 'Today' : dateRaw,
          detectedSignal: isIncome ? 'Credited / Income' : 'Debited / Expense',
        ));
      }
      buf = [];
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_actionPrefixRx.hasMatch(line) && buf.isNotEmpty) {
        flushBuf(i);
      }
      buf.add(line);
      if (_rightMetaRx.hasMatch(line) || (_parseDate(line, anchor) != null && _extractAmount(buf.join(' ')) != null)) {
        flushBuf(i);
      }
    }
    flushBuf(lines.length);

    return ParsedScreenshotResult(anchorDate: anchor, items: drafts);
  }
}
