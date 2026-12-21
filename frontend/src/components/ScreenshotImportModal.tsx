import React, { useEffect, useMemo, useState } from 'react';
import { Calendar, CheckCircle2, FileText, Image as ImageIcon, Plus, X } from 'lucide-react';
import { api, type Account, type Category, type Member } from '../api';
import {
  parseOcrScreenshotResult,
  parsePlainReceiptText,
  toYmdLocal,
  type ParsedTransactionDraft,
} from '../utils/screenshotParser';
import type { AndroidOcrScanResult } from '../vite-env';

interface Props {
  accounts: Account[];
  members: Member[];
  categories: Category[];
  onClose: () => void;
  onImported: (message: string) => Promise<void> | void;
}

function moneyInr(val: number) {
  return new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', maximumFractionDigits: 2 }).format(val);
}

export const ScreenshotImportModal: React.FC<Props> = ({
  accounts,
  members,
  categories,
  onClose,
  onImported,
}) => {
  const [referenceYmd, setReferenceYmd] = useState<string>(() => toYmdLocal(new Date()));
  const [defaultAccountId, setDefaultAccountId] = useState<string>(() => accounts[0]?.id || '');
  const [defaultMemberId, setDefaultMemberId] = useState<string>(() => accounts[0]?.member_id || '');
  const [drafts, setDrafts] = useState<ParsedTransactionDraft[]>([]);
  const [lastScan, setLastScan] = useState<AndroidOcrScanResult | null>(null);
  const [pasteMode, setPasteMode] = useState(false);
  const [pastedText, setPastedText] = useState('');
  const [scanning, setScanning] = useState(false);
  const [saving, setSaving] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const [localCategories, setLocalCategories] = useState<Category[]>(categories);

  useEffect(() => {
    setLocalCategories(categories);
  }, [categories]);

  function pickDefaultCategory(txType: 'expense' | 'income', desc: string): string {
    const matching = localCategories.filter((c) => c.transaction_type === txType);
    if (matching.length === 0) return '';
    const low = desc.toLowerCase();
    const matched = matching.find(
      (c) =>
        (low.includes('sekura') && c.name.toLowerCase().includes('sekura')) ||
        (low.includes('salary') && c.name.toLowerCase().includes('salary')) ||
        (low.includes('office') && c.name.toLowerCase().includes('office')),
    );
    if (matched) return matched.id;
    const other = matching.find((c) => c.name.toLowerCase().includes('other'));
    return other?.id || matching[0].id;
  }

  function hydrateDrafts(items: ParsedTransactionDraft[]) {
    const accObj = accounts.find((a) => a.id === defaultAccountId);
    const fallbackMem = accObj?.member_id || defaultMemberId || '';
    return items.map((d) => ({
      ...d,
      accountId: d.accountId || defaultAccountId,
      memberId: d.memberId || fallbackMem,
      categoryId: d.categoryId || pickDefaultCategory(d.transactionType, d.description),
    }));
  }

  useEffect(() => {
    window.__onAndroidOcrResult = (payload: AndroidOcrScanResult) => {
      setScanning(false);
      if (payload.canceled) return;
      if (payload.error) {
        setErrorMsg(payload.error);
        return;
      }
      setLastScan(payload);
      setPasteMode(false);
      const refDate = new Date(`${referenceYmd}T12:00:00`);
      const parsed = parseOcrScreenshotResult(payload, refDate);
      setDrafts(hydrateDrafts(parsed.items));
      if (parsed.items.length === 0) {
        setErrorMsg('No UPI rows matched cleanly. You can switch to "Paste Text" and edit directly.');
        setPastedText(payload.fullText || '');
      }
    };
    return () => {
      delete window.__onAndroidOcrResult;
    };
  }, [referenceYmd, defaultAccountId, defaultMemberId, accounts, localCategories]);

  function handleTriggerGalleryScan() {
    setErrorMsg('');
    if (window.AndroidApp?.pickAndScanScreenshot) {
      setScanning(true);
      window.AndroidApp.pickAndScanScreenshot();
    } else {
      setPasteMode(true);
      setErrorMsg(
        'On-device Gallery OCR runs inside the Android app. In browser mode, paste your PhonePe / GPay / Bank SMS text below to extract date-wise.',
      );
    }
  }

  function handleParseText() {
    setErrorMsg('');
    if (!pastedText.trim()) {
      setErrorMsg('Please paste transaction text to extract.');
      return;
    }
    setLastScan(null);
    const refDate = new Date(`${referenceYmd}T12:00:00`);
    const parsed = parsePlainReceiptText(pastedText, refDate);
    setDrafts(hydrateDrafts(parsed.items));
    if (parsed.items.length === 0) {
      setErrorMsg('Could not detect any currency amounts (e.g. ₹40 or +₹15,000).');
    } else {
      setPasteMode(false);
    }
  }

  function handleReferenceDateChange(newYmd: string) {
    setReferenceYmd(newYmd);
    const refDate = new Date(`${newYmd}T12:00:00`);
    if (lastScan) {
      const reparsed = parseOcrScreenshotResult(lastScan, refDate);
      setDrafts(hydrateDrafts(reparsed.items));
    } else if (pastedText.trim()) {
      const reparsed = parsePlainReceiptText(pastedText, refDate);
      setDrafts(hydrateDrafts(reparsed.items));
    }
  }

  function updateDraft(id: string, patch: Partial<ParsedTransactionDraft>) {
    setDrafts((prev) => prev.map((d) => (d.id === id ? { ...d, ...patch } : d)));
  }

  async function handleAddInlineCategory(draft: ParsedTransactionDraft) {
    const name = window.prompt(
      `Enter new ${draft.transactionType === 'income' ? 'Income' : 'Expense'} category (e.g. Office (Sekura)):`,
    );
    if (!name || name.trim().length < 2) return;
    try {
      const created = await api.addCategory({
        name: name.trim(),
        transaction_type: draft.transactionType,
      });
      setLocalCategories((prev) => [...prev, created]);
      updateDraft(draft.id, { categoryId: created.id });
    } catch (e) {
      setErrorMsg(e instanceof Error ? e.message : 'Failed to create category');
    }
  }

  const groupedByDate = useMemo(() => {
    const sorted = [...drafts].sort((a, b) => b.dateYmd.localeCompare(a.dateYmd));
    const map = new Map<string, ParsedTransactionDraft[]>();
    for (const d of sorted) {
      const arr = map.get(d.dateYmd) || [];
      arr.push(d);
      map.set(d.dateYmd, arr);
    }
    return Array.from(map.entries());
  }, [drafts]);

  const selectedItems = drafts.filter((d) => d.selected);
  const selectedExp = selectedItems
    .filter((d) => d.transactionType === 'expense')
    .reduce((s, d) => s + Number(d.amount || 0), 0);
  const selectedInc = selectedItems
    .filter((d) => d.transactionType === 'income')
    .reduce((s, d) => s + Number(d.amount || 0), 0);

  async function handleSaveBatch() {
    if (selectedItems.length === 0) {
      setErrorMsg('Select at least one transaction to import.');
      return;
    }
    for (const item of selectedItems) {
      if (!item.accountId) {
        setErrorMsg(`Select an Account for "${item.description}".`);
        return;
      }
      if (!item.amount || item.amount <= 0) {
        setErrorMsg(`Enter a valid amount for "${item.description}".`);
        return;
      }
    }
    setSaving(true);
    setErrorMsg('');
    try {
      const batchStamp = Date.now();
      const res = await api.batchTransactions(
        selectedItems.map((item, idx) => ({
          account_id: item.accountId,
          member_id: item.memberId || null,
          category_id: item.categoryId || null,
          transaction_type: item.transactionType,
          amount: Number(item.amount).toFixed(2),
          description: item.description.trim() || 'UPI Transaction',
          transaction_date: `${item.dateYmd}T12:00:00+05:30`,
          client_request_id: `web_scr_${batchStamp}_${idx}`,
        })),
      );
      await onImported(`Imported ${res.created_count} date-wise transaction(s) from screenshot!`);
      onClose();
    } catch (e) {
      setErrorMsg(e instanceof Error ? e.message : 'Batch import failed');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="modal-backdrop" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose(); }}>
      <section
        className="modal"
        style={{ maxWidth: 680, width: '96%', maxHeight: '90vh', overflowY: 'auto' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="modal-head">
          <div>
            <h2>📷 Scan Screenshot (Date-Wise Import)</h2>
            <p className="muted" style={{ fontSize: 12, marginTop: 2 }}>
              Extracts amounts date-wise and prompts you to confirm Expense vs Income for each row.
            </p>
          </div>
          <button onClick={onClose} aria-label="Close"><X size={18} /></button>
        </div>

        <div className="form-stack" style={{ display: 'flex', flexDirection: 'column', gap: 12, marginTop: 8 }}>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            <button
              type="button"
              className="primary"
              onClick={handleTriggerGalleryScan}
              disabled={scanning}
              style={{ flex: 1, minWidth: 180 }}
            >
              <ImageIcon size={15} /> {scanning ? 'Scanning Screenshot...' : 'Pick Payment Screenshot'}
            </button>
            <button
              type="button"
              className="secondary"
              onClick={() => setPasteMode((v) => !v)}
            >
              <FileText size={15} /> {pasteMode ? 'Hide Text Paste' : 'Paste UPI / SMS Text'}
            </button>
          </div>

          <div className="grid-2" style={{ gap: 10 }}>
            <label style={{ fontSize: 12, fontWeight: 600 }}>
              Screenshot Taken Date
              <input
                type="date"
                value={referenceYmd}
                onChange={(e) => handleReferenceDateChange(e.target.value)}
              />
            </label>
            <label style={{ fontSize: 12, fontWeight: 600 }}>
              Default Account (Debited / Credited)
              <select
                value={defaultAccountId}
                onChange={(e) => {
                  const id = e.target.value;
                  const acc = accounts.find((a) => a.id === id);
                  setDefaultAccountId(id);
                  setDefaultMemberId(acc?.member_id || '');
                  setDrafts((prev) =>
                    prev.map((d) => ({ ...d, accountId: id, memberId: acc?.member_id || '' })),
                  );
                }}
              >
                {accounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name} ({moneyInr(Number(a.current_balance))})
                  </option>
                ))}
              </select>
            </label>
          </div>

          <label style={{ fontSize: 12, fontWeight: 600 }}>
            Default Family Member
            <select
              value={defaultMemberId}
              onChange={(e) => {
                const mid = e.target.value;
                setDefaultMemberId(mid);
                setDrafts((prev) => prev.map((d) => ({ ...d, memberId: mid })));
              }}
            >
              <option value="">Household / Shared</option>
              {members.map((m) => (
                <option key={m.id} value={m.id}>{m.name}</option>
              ))}
            </select>
          </label>

          {pasteMode && (
            <div style={{ background: '#f6faf7', padding: 12, borderRadius: 10, border: '1px solid #d9e6dc' }}>
              <textarea
                rows={5}
                value={pastedText}
                onChange={(e) => setPastedText(e.target.value)}
                placeholder="Paste PhonePe / GPay / Bank SMS rows here..."
                style={{ width: '100%', padding: 8, borderRadius: 8, border: '1px solid #cbd9cf' }}
              />
              <button type="button" className="primary btn-sm" style={{ marginTop: 8 }} onClick={handleParseText}>
                Extract Date-Wise Transactions
              </button>
            </div>
          )}

          {errorMsg && (
            <div className="error inline-error">
              <span>{errorMsg}</span>
              <button onClick={() => setErrorMsg('')}><X size={14} /></button>
            </div>
          )}

          {groupedByDate.length === 0 ? (
            <div style={{ textAlign: 'center', padding: '20px 12px', color: '#6b7b70', fontSize: 13 }}>
              Tap <strong>Pick Payment Screenshot</strong> (or <strong>Paste UPI / SMS Text</strong>) to extract transactions grouped by date.
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              {groupedByDate.map(([dateKey, items]) => {
                const dayExp = items
                  .filter((i) => i.selected && i.transactionType === 'expense')
                  .reduce((s, i) => s + Number(i.amount), 0);
                const dayInc = items
                  .filter((i) => i.selected && i.transactionType === 'income')
                  .reduce((s, i) => s + Number(i.amount), 0);

                return (
                  <div key={dateKey} style={{ border: '1px solid #dbe6dd', borderRadius: 12, overflow: 'hidden' }}>
                    <div
                      style={{
                        background: '#10251D',
                        color: '#fff',
                        padding: '8px 12px',
                        display: 'flex',
                        justifyContent: 'space-between',
                        alignItems: 'center',
                        flexWrap: 'wrap',
                        gap: 8,
                      }}
                    >
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                        <Calendar size={14} />
                        <strong>{dateKey}</strong>
                        <span style={{ fontSize: 12, opacity: 0.85 }}>
                          ({items.length} item{items.length > 1 ? 's' : ''} · Out {moneyInr(dayExp)} · In {moneyInr(dayInc)})
                        </span>
                      </div>
                      <input
                        type="date"
                        value={dateKey}
                        onChange={(e) => {
                          const next = e.target.value;
                          if (!next) return;
                          setDrafts((prev) =>
                            prev.map((d) => (d.dateYmd === dateKey ? { ...d, dateYmd: next } : d)),
                          );
                        }}
                        style={{
                          background: 'rgba(255,255,255,0.14)',
                          color: '#fff',
                          border: '1px solid rgba(255,255,255,0.28)',
                          borderRadius: 6,
                          padding: '2px 6px',
                          fontSize: 11,
                        }}
                      />
                    </div>

                    <div style={{ padding: 10, display: 'flex', flexDirection: 'column', gap: 10 }}>
                      {items.map((item) => {
                        const cats = localCategories.filter((c) => c.transaction_type === item.transactionType);
                        const catVal = cats.some((c) => c.id === item.categoryId)
                          ? item.categoryId
                          : cats[0]?.id || '';

                        return (
                          <div
                            key={item.id}
                            style={{
                              border: item.selected ? '1px solid #236B49' : '1px solid #e2e8e3',
                              borderRadius: 10,
                              padding: 10,
                              background: item.selected ? '#fff' : '#f8faf8',
                              opacity: item.selected ? 1 : 0.6,
                            }}
                          >
                            <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 8 }}>
                              <input
                                type="checkbox"
                                checked={item.selected}
                                onChange={(e) => updateDraft(item.id, { selected: e.target.checked })}
                              />
                              <div style={{ flex: 1 }}>
                                <div style={{ fontWeight: 700, fontSize: 14 }}>{item.description}</div>
                                <div style={{ fontSize: 11, color: '#6b7b70', display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap', marginTop: 2 }}>
                                  <span>{item.dateRaw}</span>
                                  <span
                                    style={{
                                      padding: '1px 6px',
                                      borderRadius: 4,
                                      fontWeight: 700,
                                      fontSize: 10,
                                      background: item.transactionType === 'income' ? '#e6f5eb' : '#faebee',
                                      color: item.transactionType === 'income' ? '#236B49' : '#B84F5C',
                                    }}
                                  >
                                    {item.detectedSignal}
                                  </span>
                                </div>
                              </div>
                              <strong style={{ color: item.transactionType === 'income' ? '#236B49' : '#B84F5C' }}>
                                {moneyInr(item.amount)}
                              </strong>
                            </div>

                            <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap', marginBottom: 8 }}>
                              <span style={{ fontSize: 12, fontWeight: 700, color: '#536459' }}>Which type?</span>
                              <button
                                type="button"
                                className={item.transactionType === 'expense' ? 'primary btn-sm' : 'secondary btn-sm'}
                                style={item.transactionType === 'expense' ? { background: '#B84F5C', borderColor: '#B84F5C' } : {}}
                                onClick={() =>
                                  updateDraft(item.id, {
                                    transactionType: 'expense',
                                    categoryId: pickDefaultCategory('expense', item.description),
                                  })
                                }
                              >
                                Expense (Debit)
                              </button>
                              <button
                                type="button"
                                className={item.transactionType === 'income' ? 'primary btn-sm' : 'secondary btn-sm'}
                                onClick={() =>
                                  updateDraft(item.id, {
                                    transactionType: 'income',
                                    categoryId: pickDefaultCategory('income', item.description),
                                  })
                                }
                              >
                                Income (Credit)
                              </button>
                            </div>

                            <div className="grid-2" style={{ gap: 8 }}>
                              <input
                                type="text"
                                value={item.description}
                                onChange={(e) => updateDraft(item.id, { description: e.target.value })}
                                placeholder="Description"
                              />
                              <input
                                type="number"
                                step="0.01"
                                min="0.01"
                                value={item.amount}
                                onChange={(e) => updateDraft(item.id, { amount: Number(e.target.value) || 0 })}
                                placeholder="Amount ₹"
                              />
                              <div style={{ display: 'flex', gap: 4 }}>
                                <select
                                  style={{ flex: 1 }}
                                  value={catVal}
                                  onChange={(e) => updateDraft(item.id, { categoryId: e.target.value })}
                                >
                                  {cats.map((c) => (
                                    <option key={c.id} value={c.id}>{c.name}</option>
                                  ))}
                                </select>
                                <button
                                  type="button"
                                  className="secondary btn-sm"
                                  onClick={() => handleAddInlineCategory(item)}
                                  title="Add Category"
                                >
                                  <Plus size={14} />
                                </button>
                              </div>
                              <select
                                value={item.accountId}
                                onChange={(e) => updateDraft(item.id, { accountId: e.target.value })}
                              >
                                {accounts.map((a) => (
                                  <option key={a.id} value={a.id}>{a.name}</option>
                                ))}
                              </select>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                );
              })}
            </div>
          )}

          {drafts.length > 0 && (
            <div
              style={{
                position: 'sticky',
                bottom: 0,
                background: '#fff',
                borderTop: '1px solid #d9e6dc',
                paddingTop: 10,
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                flexWrap: 'wrap',
                gap: 8,
              }}
            >
              <div style={{ fontSize: 12, fontWeight: 700 }}>
                {selectedItems.length} selected · Out: {moneyInr(selectedExp)} · In: {moneyInr(selectedInc)}
              </div>
              <button
                type="button"
                className="primary"
                disabled={saving || selectedItems.length === 0}
                onClick={handleSaveBatch}
              >
                <CheckCircle2 size={15} /> {saving ? 'Saving...' : `Save ${selectedItems.length} Transactions`}
              </button>
            </div>
          )}
        </div>
      </section>
    </div>
  );
};
