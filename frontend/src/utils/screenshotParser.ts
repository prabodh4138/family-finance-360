import type { AndroidOcrLine, AndroidOcrScanResult } from '../vite-env';

export interface ParsedTransactionDraft {
  id: string;
  selected: boolean;
  transactionType: 'expense' | 'income';
  amount: number;
  description: string;
  dateYmd: string;
  dateTimeIso: string;
  dateRaw: string;
  detectedSignal: string;
  accountId: string;
  memberId: string;
  categoryId: string;
}

const ACTION_PREFIX_RX =
  /^(paid to|received from|money sent to|sent to|payment to|refund from|cashback from|transfer to|paid for|recharged|bill paid|added to|autopay\b)/i;

const NOISE_LINE_RX =
  /^(history|search|filters?|home|alerts|view all|download statement|all filters|transactions?|recent|5g|4g|volte|lte\+?)$/i;

const RIGHT_META_RX =
  /^(debited from|credited to|paid via|received in|upi|failed|pending|processing)$/i;

const CLOCK_RX = /^([01]?\d|2[0-3]):([0-5]\d)$/;
const CURRENCY_AMT_RX = /([+-])?\s*(?:₹|Rs\.?|INR|र|[FtT?](?=\d))\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)/i;
const BARE_AMT_RX = /^([+-])?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)$/;
const INVALID_INR_SEVEN_COMMA_RX = /^([+-])?\s*7(\d{2},\d{3}(?:\.\d{1,2})?)$/;

const REL_HOURS_RX = /(\d+)\s*(?:hr|hrs|hour|hours)\s*ago/i;
const REL_MINS_RX = /(\d+)\s*(?:min|mins|minute|minutes|sec|secs|second|seconds)\s*ago/i;
const REL_DAYS_RX = /(\d+)\s*(?:day|days)\s*ago/i;
const DAY_MONTH_RX =
  /\b(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*(?:\s*,?\s*(\d{2,4}))?\b/i;
const NUMERIC_DATE_RX = /\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b/;

const MONTH_MAP: Record<string, number> = {
  jan: 0,
  feb: 1,
  mar: 2,
  apr: 3,
  may: 4,
  jun: 5,
  jul: 6,
  aug: 7,
  sep: 8,
  sept: 8,
  oct: 9,
  nov: 10,
  dec: 11,
};

export function toYmdLocal(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function resolveAnchor(lines: AndroidOcrLine[], imageHeight: number, referenceDate?: Date): Date {
  const base = referenceDate ? new Date(referenceDate) : new Date();
  for (const line of lines) {
    if (line.top <= imageHeight * 0.08) {
      const m = line.text.trim().match(CLOCK_RX);
      if (m) {
        return new Date(base.getFullYear(), base.getMonth(), base.getDate(), Number(m[1]), Number(m[2]), 0);
      }
    }
  }
  return base;
}

function parseDateExpression(text: string, anchor: Date): Date | null {
  const t = text.trim();
  if (!t) return null;

  if (/\bjust now\b/i.test(t)) return new Date(anchor);

  const minM = t.match(REL_MINS_RX);
  if (minM) {
    return new Date(anchor.getTime() - Number(minM[1]) * 60_000);
  }

  const hrM = t.match(REL_HOURS_RX);
  if (hrM) {
    return new Date(anchor.getTime() - Number(hrM[1]) * 3_600_000);
  }

  const dayM = t.match(REL_DAYS_RX);
  if (dayM) {
    return new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate() - Number(dayM[1]), 12, 0);
  }

  if (/\byesterday\b/i.test(t)) {
    return new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate() - 1, 12, 0);
  }
  if (/\btoday\b/i.test(t)) {
    return new Date(anchor);
  }

  const dm = t.match(DAY_MONTH_RX);
  if (dm) {
    const day = Number(dm[1]);
    const mon = MONTH_MAP[dm[2].toLowerCase()];
    if (mon !== undefined && day >= 1 && day <= 31) {
      let year = anchor.getFullYear();
      if (dm[3]) {
        const rawY = Number(dm[3]);
        year = rawY < 100 ? 2000 + rawY : rawY;
      } else {
        const candidate = new Date(year, mon, day, 12, 0);
        if (candidate.getTime() > anchor.getTime() + 2 * 86_400_000) {
          year -= 1;
        }
      }
      return new Date(year, mon, day, 12, 0);
    }
  }

  const nd = t.match(NUMERIC_DATE_RX);
  if (nd) {
    const d = Number(nd[1]);
    const m = Number(nd[2]) - 1;
    const rawY = Number(nd[3]);
    const y = rawY < 100 ? 2000 + rawY : rawY;
    if (m >= 0 && m <= 11 && d >= 1 && d <= 31) {
      return new Date(y, m, d, 12, 0);
    }
  }

  return null;
}

function extractAmount(
  text: string,
  allowBare = false,
): { amount: number; isCredit: boolean | null; realCurrency: boolean; inferredSeven: boolean; rawDigits: string } | null {
  const t = text.trim();
  if (!t) return null;

  const m = t.match(CURRENCY_AMT_RX);
  if (m) {
    const rawDigits = m[2];
    const val = Number(rawDigits.replace(/,/g, ''));
    if (Number.isFinite(val) && val > 0 && val <= 100_000_000) {
      const isCredit = m[1] === '+' ? true : m[1] === '-' ? false : null;
      return { amount: val, isCredit, realCurrency: true, inferredSeven: false, rawDigits };
    }
  }

  // Catch PhonePe "+715,000" where ₹ was read as 7 before "15,000" (invalid INR grouping)
  const sevenComma = t.match(INVALID_INR_SEVEN_COMMA_RX);
  if (sevenComma) {
    const rawDigits = sevenComma[2];
    const val = Number(rawDigits.replace(/,/g, ''));
    if (Number.isFinite(val) && val > 0) {
      const isCredit = sevenComma[1] === '+' ? true : sevenComma[1] === '-' ? false : null;
      return { amount: val, isCredit, realCurrency: false, inferredSeven: true, rawDigits };
    }
  }

  if (allowBare) {
    const bm = t.match(BARE_AMT_RX);
    if (bm) {
      const rawDigits = bm[2];
      const val = Number(rawDigits.replace(/,/g, ''));
      if (Number.isFinite(val) && val > 0 && val <= 10_000_000) {
        const isCredit = bm[1] === '+' ? true : bm[1] === '-' ? false : null;
        return { amount: val, isCredit, realCurrency: false, inferredSeven: false, rawDigits };
      }
    }
  }
  return null;
}

/**
 * If an entire UPI screenshot lost every '₹' symbol and ML Kit misread '₹' as a leading '7'
 * across the bare amount rows (e.g. "740", "730", "770", "710", "+715,000"), strip that leading '7'.
 */
function stripConsistentLeadingSevenMisread(
  candidates: Array<{ draft: ParsedTransactionDraft; realCurrency: boolean; inferredSeven: boolean; rawDigits: string }>,
): ParsedTransactionDraft[] {
  if (candidates.length >= 2) {
    const anyRealCurrency = candidates.some((c) => c.realCurrency);
    const bareRows = candidates.filter((c) => !c.realCurrency && !c.inferredSeven);
    const allStartWithSeven =
      bareRows.every((c) => /^7[1-9]\d*(?:,\d{3})*(?:\.\d{1,2})?$/.test(c.rawDigits)) &&
      (candidates.some((c) => c.inferredSeven) || bareRows.length >= 2);

    if (!anyRealCurrency && allStartWithSeven) {
      return candidates.map((c) => {
        if (c.inferredSeven) return c.draft;
        const fixedDigits = c.rawDigits.slice(1).replace(/,/g, '');
        const fixedAmt = Number(fixedDigits);
        if (Number.isFinite(fixedAmt) && fixedAmt > 0) {
          return { ...c.draft, amount: fixedAmt };
        }
        return c.draft;
      });
    }
  }
  return candidates.map((c) => c.draft);
}

export function parseOcrScreenshotResult(
  scan: AndroidOcrScanResult,
  referenceDate?: Date,
): { anchorDate: Date; items: ParsedTransactionDraft[] } {
  const lines = scan.lines || [];
  const w = scan.imageWidth && scan.imageWidth > 0 ? scan.imageWidth : 1080;
  const h = scan.imageHeight && scan.imageHeight > 0 ? scan.imageHeight : 2400;
  const anchor = resolveAnchor(lines, h, referenceDate);

  const contentLines = lines.filter((l) => {
    const txt = l.text.trim();
    if (!txt) return false;
    if (l.top < h * 0.12 || l.bottom > h * 0.89) return false;
    if (NOISE_LINE_RX.test(txt) || CLOCK_RX.test(txt)) return false;
    return true;
  });

  if (contentLines.length === 0) {
    if (scan.fullText?.trim()) {
      return parsePlainReceiptText(scan.fullText, anchor);
    }
    return { anchorDate: anchor, items: [] };
  }

  const avgHeight =
    contentLines.reduce((s, l) => s + (Math.abs(l.bottom - l.top) || 32), 0) / contentLines.length;

  const leftLines: AndroidOcrLine[] = [];
  const rightLines: AndroidOcrLine[] = [];

  for (const l of contentLines) {
    const txt = l.text.trim();
    const centerX = (l.left + l.right) / 2;
    const isRightMeta = RIGHT_META_RX.test(txt);
    const hasRightAmount = extractAmount(txt, l.left >= w * 0.52) !== null;
    if (l.left >= w * 0.54 || isRightMeta || (hasRightAmount && centerX >= w * 0.62)) {
      rightLines.push(l);
    } else {
      leftLines.push(l);
    }
  }

  leftLines.sort((a, b) => a.top - b.top);
  rightLines.sort((a, b) => a.top - b.top);

  if (leftLines.length === 0 && scan.fullText) {
    return parsePlainReceiptText(scan.fullText, anchor);
  }

  const clusters: AndroidOcrLine[][] = [];
  let current: AndroidOcrLine[] = [];
  for (const line of leftLines) {
    if (current.length === 0) {
      current.push(line);
      continue;
    }
    const prev = current[current.length - 1];
    const prevWasDate = parseDateExpression(prev.text, anchor) !== null;
    const startsAction = ACTION_PREFIX_RX.test(line.text.trim());
    const largeGap = line.top - prev.bottom > avgHeight * 2.2;
    if (prevWasDate || startsAction || largeGap) {
      clusters.push(current);
      current = [line];
    } else {
      current.push(line);
    }
  }
  if (current.length > 0) clusters.push(current);

  const assignedRight: AndroidOcrLine[][] = clusters.map(() => []);
  for (const rLine of rightLines) {
    const rMid = (rLine.top + rLine.bottom) / 2;
    let bestIdx = -1;
    let bestDist = Infinity;
    for (let i = 0; i < clusters.length; i++) {
      const top = clusters[i][0].top;
      const bottom = clusters[i][clusters[i].length - 1].bottom;
      const mid = (top + bottom) / 2;
      if (rMid >= top - avgHeight * 1.6 && rMid <= bottom + avgHeight * 1.6) {
        const d = Math.abs(rMid - mid);
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
    }
    if (bestIdx >= 0) assignedRight[bestIdx].push(rLine);
  }

  const rawCandidates: Array<{
    draft: ParsedTransactionDraft;
    realCurrency: boolean;
    inferredSeven: boolean;
    rawDigits: string;
  }> = [];
  clusters.forEach((leftCluster, idx) => {
    const rightCluster = assignedRight[idx];
    let amount: number | null = null;
    let isCredit: boolean | null = null;
    let realCurrency = false;
    let inferredSeven = false;
    let rawDigits = '';

    for (const r of rightCluster) {
      const res = extractAmount(r.text, true);
      if (res) {
        amount = res.amount;
        isCredit = isCredit ?? res.isCredit;
        realCurrency = res.realCurrency;
        inferredSeven = res.inferredSeven;
        rawDigits = res.rawDigits;
        break;
      }
    }
    if (!amount) {
      for (const l of leftCluster) {
        const res = extractAmount(l.text, false);
        if (res) {
          amount = res.amount;
          isCredit = isCredit ?? res.isCredit;
          realCurrency = res.realCurrency;
          inferredSeven = res.inferredSeven;
          rawDigits = res.rawDigits;
          break;
        }
      }
    }
    if (!amount || amount <= 0) return;

    let txDate: Date | null = null;
    let dateRaw = '';
    const descParts: string[] = [];

    for (const l of leftCluster) {
      const t = l.text.trim();
      const d = parseDateExpression(t, anchor);
      if (d && !txDate) {
        txDate = d;
        dateRaw = t;
        continue;
      }
      const cleaned = t.replace(new RegExp(CURRENCY_AMT_RX.source, 'gi'), '').trim();
      if (cleaned && !RIGHT_META_RX.test(cleaned)) descParts.push(cleaned);
    }

    const joined = [...leftCluster.map((x) => x.text), ...rightCluster.map((x) => x.text)]
      .join(' ')
      .toLowerCase();

    let txType: 'expense' | 'income' = 'expense';
    let signal = 'Debited (Expense)';
    if (
      isCredit === true ||
      joined.includes('credited') ||
      joined.includes('received from') ||
      joined.includes('refund from') ||
      joined.includes('cashback')
    ) {
      txType = 'income';
      signal = isCredit === true ? 'Credited (+₹ Income)' : 'Credited (Income)';
    }

    let description = descParts.join(' ').replace(/\s+/g, ' ').trim();
    if (description.length < 2) description = txType === 'income' ? 'UPI Receipt' : 'UPI Payment';
    if (description.length > 220) description = description.slice(0, 220);

    const finalDate = txDate ?? anchor;
    rawCandidates.push({
      realCurrency,
      inferredSeven,
      rawDigits,
      draft: {
        id: `ocr_${idx}_${Date.now()}`,
        selected: true,
        transactionType: txType,
        amount,
        description,
        dateYmd: toYmdLocal(finalDate),
        dateTimeIso: finalDate.toISOString(),
        dateRaw: dateRaw || 'Today',
        detectedSignal: signal,
        accountId: '',
        memberId: '',
        categoryId: '',
      },
    });
  });

  const items = stripConsistentLeadingSevenMisread(rawCandidates);

  if (items.length === 0 && scan.fullText?.trim()) {
    return parsePlainReceiptText(scan.fullText, anchor);
  }
  return { anchorDate: anchor, items };
}

export function parsePlainReceiptText(
  rawText: string,
  referenceDate?: Date,
): { anchorDate: Date; items: ParsedTransactionDraft[] } {
  const anchor = referenceDate ? new Date(referenceDate) : new Date();
  const lines = rawText
    .split(/\r?\n/)
    .map((e) => e.trim())
    .filter((e) => e.length > 0 && !NOISE_LINE_RX.test(e));

  const items: ParsedTransactionDraft[] = [];
  let buf: string[] = [];

  const flush = (idx: number) => {
    if (buf.length === 0) return;
    const joined = buf.join(' ');
    const amt = extractAmount(joined, false);
    if (amt) {
      let parsedDate: Date | null = null;
      let dateRaw = '';
      const descParts: string[] = [];
      for (const piece of buf) {
        const d = parseDateExpression(piece, anchor);
        if (d && !parsedDate) {
          parsedDate = d;
          dateRaw = piece;
          continue;
        }
        if (RIGHT_META_RX.test(piece)) continue;
        const cleaned = piece.replace(new RegExp(CURRENCY_AMT_RX.source, 'gi'), '').trim();
        if (cleaned) descParts.push(cleaned);
      }
      const low = joined.toLowerCase();
      const isIncome =
        amt.isCredit === true ||
        low.includes('credited') ||
        low.includes('received from') ||
        low.includes('refund from') ||
        low.includes('cashback');
      let desc = descParts.join(' ').replace(/\s+/g, ' ').trim();
      if (desc.length < 2) desc = isIncome ? 'UPI Credit' : 'UPI Debit';
      const finalDate = parsedDate ?? anchor;
      items.push({
        id: `txt_${idx}_${Date.now()}`,
        selected: true,
        transactionType: isIncome ? 'income' : 'expense',
        amount: amt.amount,
        description: desc.slice(0, 220),
        dateYmd: toYmdLocal(finalDate),
        dateTimeIso: finalDate.toISOString(),
        dateRaw: dateRaw || 'Today',
        detectedSignal: isIncome ? 'Credited / Income' : 'Debited / Expense',
        accountId: '',
        memberId: '',
        categoryId: '',
      });
    }
    buf = [];
  };

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (ACTION_PREFIX_RX.test(line) && buf.length > 0) flush(i);
    buf.push(line);
    if (RIGHT_META_RX.test(line) || (parseDateExpression(line, anchor) && extractAmount(buf.join(' ')))) {
      flush(i);
    }
  }
  flush(lines.length);
  return { anchorDate: anchor, items };
}
