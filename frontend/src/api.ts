function getApiBase(): string {
  const envUrl = import.meta.env.VITE_API_BASE_URL;
  if (typeof window !== 'undefined') {
    const host = window.location.hostname;
    // When running on Render Cloud frontend
    if (host.includes('onrender.com')) {
      if (envUrl && !envUrl.includes('localhost') && !envUrl.includes('127.0.0.1')) {
        return envUrl;
      }
      return 'https://family-finance-360-backend.onrender.com/api/v1';
    }
    // When running locally via 127.0.0.1 or LAN IP
    if (host && host !== 'localhost') {
      return `${window.location.protocol}//${host}:8000/api/v1`;
    }
  }
  return envUrl || 'http://localhost:8000/api/v1';
}

const API_BASE = getApiBase();

export function getToken() {
  return localStorage.getItem('ff360_access_token');
}

async function request<T>(path: string, options: RequestInit = {}): Promise<T> {
  const token = getToken();
  try {
    const response = await fetch(`${API_BASE}${path}`, {
      ...options,
      headers: {
        'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...options.headers,
      },
    });
    if (!response.ok) {
      const body = await response.json().catch(() => ({}));
      throw new Error(body.detail || `Request failed (${response.status})`);
    }
    if (response.status === 204) return undefined as T;
    return response.json() as Promise<T>;
  } catch (err: any) {
    if (err.name === 'TypeError' && (err.message === 'Failed to fetch' || err.message.includes('fetch'))) {
      if (typeof window !== 'undefined' && window.location.hostname.includes('onrender.com')) {
        throw new Error('Unable to connect to the backend server. The cloud server may be waking up (takes ~30-50 seconds on free tier). Please wait a moment and try again.');
      } else {
        throw new Error(`Unable to connect to backend server at ${API_BASE}. Please ensure your backend is running (run-production.bat or uvicorn).`);
      }
    }
    throw err;
  }
}

export interface UserMe {
  id: string;
  email: string;
  full_name: string;
  role: 'admin' | 'member';
  household_id: string;
  household_name: string;
  currency: string;
  member_id?: string | null;
  member_name?: string | null;
  must_change_password?: boolean;
}

export interface Member {
  id: string;
  name: string;
  relationship_label: string;
  email?: string | null;
  role: 'admin' | 'member';
  user_id?: string | null;
  household_id?: string | null;
  household_name?: string | null;
  can_login: boolean;
  is_active: boolean;
  account_count: number;
  total_balance: string | number;
}

export interface FamilySummary {
  id: string;
  name: string;
  currency: string;
  member_count: number;
  account_count: number;
  is_active_workspace: boolean;
}

export interface AppRelease {
  id: string;
  platform: string;
  version_code: number;
  version_name: string;
  min_supported_version_code: number;
  is_mandatory: boolean;
  download_url: string;
  release_notes?: string | null;
  published_by_email?: string | null;
  is_active: boolean;
  created_at: string;
}

export interface Account {
  id: string;
  name: string;
  account_type: string;
  opening_balance: string | number;
  current_balance: string | number;
  member_id?: string | null;
  member_name?: string | null;
  is_active: boolean;
}

export interface MemberBalance {
  member_id?: string | null;
  member_name: string;
  relationship_label: string;
  role: string;
  email?: string | null;
  total_balance: string | number;
  account_count: number;
  accounts: Account[];
}

export interface Category {
  id: string;
  name: string;
  transaction_type: 'income' | 'expense' | 'transfer';
  is_active: boolean;
}

export interface Transaction {
  id: string;
  account_id: string;
  account_name?: string;
  member_id?: string | null;
  member_name?: string | null;
  category_id?: string | null;
  category_name?: string | null;
  transfer_account_id?: string | null;
  transfer_account_name?: string | null;
  direction?: 'in' | 'out' | null;
  loan_id?: string | null;
  transaction_type: 'income' | 'expense' | 'transfer';
  amount: string | number;
  description: string;
  transaction_date: string;
  client_request_id?: string | null;
}

export interface NewTransaction {
  account_id: string;
  member_id?: string | null;
  category_id?: string | null;
  transaction_type: 'income' | 'expense';
  amount: string | number;
  description: string;
  transaction_date: string;
  client_request_id: string;
}

export interface CategoryBreakdown {
  category_name: string;
  total_amount: string | number;
  transaction_type: string;
  percentage: number;
}

export interface MonthlyTrend {
  month: string;
  income: string | number;
  expense: string | number;
  savings: string | number;
}

export interface Summary {
  combined_balance: string | number;
  member_balances: MemberBalance[];
  total_income: string | number;
  total_expenses: string | number;
  net_savings: string | number;
  transaction_count: number;
  category_breakdown: CategoryBreakdown[];
  monthly_trend: MonthlyTrend[];
}

export interface AuditLog {
  id: string;
  actor_user_id: string;
  actor_name?: string | null;
  entity_type: string;
  entity_id: string;
  action: string;
  details?: string | null;
  created_at: string;
}

export interface Budget {
  id: string;
  name: string;
  category_id?: string | null;
  category_name?: string | null;
  monthly_limit: string | number;
  spent_amount: string | number;
  month?: string | null;
  is_active: boolean;
}

export interface SavingsGoal {
  id: string;
  name: string;
  target_amount: string | number;
  current_amount: string | number;
  target_date?: string | null;
  notes?: string | null;
  is_completed: boolean;
}

export interface Loan {
  id: string;
  person_name: string;
  loan_type: 'lent' | 'borrowed';
  principal_amount: string | number;
  repaid_amount: string | number;
  remaining_amount: string | number;
  account_id?: string | null;
  account_name?: string | null;
  member_id?: string | null;
  member_name?: string | null;
  loan_date?: string | null;
  due_date?: string | null;
  description?: string | null;
  is_settled: boolean;
  created_at?: string | null;
}

export interface StatementEntry {
  id: string;
  transaction_date: string;
  description: string;
  entry_type: 'credit' | 'debit';
  amount: string | number;
  debit_amount: string | number;
  credit_amount: string | number;
  running_balance: string | number;
  category_name?: string | null;
  member_name?: string | null;
  transfer_account_name?: string | null;
}

export interface AccountStatement {
  account_id: string;
  account_name: string;
  account_type: string;
  from_date: string;
  to_date: string;
  opening_balance: string | number;
  total_credits: string | number;
  total_debits: string | number;
  closing_balance: string | number;
  transaction_count: number;
  entries: StatementEntry[];
}

export interface TransferPayload {
  from_account_id: string;
  to_account_id: string;
  amount: string | number;
  description: string;
  transaction_date: string;
  member_id?: string | null;
}

export const api = {
  // Auth
  login: (email: string, password: string) =>
    request<{ access_token: string; token_type?: string; must_change_password?: boolean }>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    }),
  register: (payload: { email: string; full_name: string; password: string; household_name?: string }) =>
    request<{ access_token: string; token_type?: string; must_change_password?: boolean }>('/auth/register', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  me: () => request<UserMe>('/auth/me'),
  changePassword: (new_password: string) =>
    request<{ message: string }>('/auth/change-password', {
      method: 'POST',
      body: JSON.stringify({ new_password }),
    }),
  forgotPassword: (email: string) =>
    request<{
      message: string;
      email: string;
      expires_in_minutes: number;
      delivery_mode: string;
      dev_otp?: string | null;
    }>('/auth/forgot-password', {
      method: 'POST',
      body: JSON.stringify({ email }),
    }),
  verifyResetOtp: (email: string, otp: string) =>
    request<{ valid: boolean; message: string }>('/auth/verify-reset-otp', {
      method: 'POST',
      body: JSON.stringify({ email, otp }),
    }),
  resetPasswordWithOtp: (email: string, otp: string, new_password: string) =>
    request<{ access_token: string; token_type?: string; must_change_password?: boolean }>('/auth/reset-password-otp', {
      method: 'POST',
      body: JSON.stringify({ email, otp, new_password }),
    }),

  // Categories
  categories: () => request<Category[]>('/categories'),
  addCategory: (payload: { name: string; transaction_type: string }) =>
    request<Category>('/categories', { method: 'POST', body: JSON.stringify(payload) }),

  // Members
  members: () => request<Member[]>('/members'),
  addMember: (payload: {
    name: string;
    relationship_label: string;
    email?: string;
    role?: string;
    household_id?: string;
    initial_password?: string;
    initial_account_name?: string;
    initial_account_type?: string;
    initial_account_balance?: string | number;
  }) => request<Member>('/members', { method: 'POST', body: JSON.stringify(payload) }),
  updateMember: (id: string, payload: {
    name?: string;
    relationship_label?: string;
    email?: string;
    role?: string;
    is_active?: boolean;
  }) => request<Member>(`/members/${id}`, { method: 'PUT', body: JSON.stringify(payload) }),
  editMember: (id: string, payload: { name: string; relationship_label: string }) =>
    request<Member>(`/members/${id}`, { method: 'PUT', body: JSON.stringify(payload) }),
  resetMemberPassword: (memberId: string, new_password: string) =>
    request<{ message: string }>(`/members/${memberId}/reset-password`, {
      method: 'POST',
      body: JSON.stringify({ new_password }),
    }),
  deleteMember: (id: string) => request<void>(`/members/${id}`, { method: 'DELETE' }),

  // Accounts & Transfers
  accounts: () => request<Account[]>('/accounts'),
  addAccount: (payload: { name: string; account_type: string; opening_balance: string | number; member_id?: string | null }) =>
    request<Account>('/accounts', { method: 'POST', body: JSON.stringify(payload) }),
  updateAccount: (id: string, payload: {
    name?: string;
    account_type?: string;
    opening_balance?: string | number;
    member_id?: string | null;
    is_active?: boolean;
  }) => request<Account>(`/accounts/${id}`, { method: 'PUT', body: JSON.stringify(payload) }),
  deleteAccount: (id: string) => request<void>(`/accounts/${id}`, { method: 'DELETE' }),
  transferFunds: (payload: TransferPayload) =>
    request<{ message: string; from_account_balance: string | number; to_account_balance: string | number }>('/accounts/transfer', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  getAccountStatement: (accountId: string, fromDate: string, toDate: string) =>
    request<AccountStatement>(`/accounts/${accountId}/statement?from_date=${fromDate}&to_date=${toDate}`),
  exportStatementCsvUrl: (accountId: string, fromDate: string, toDate: string) =>
    `${API_BASE}/accounts/${accountId}/statement/export/csv?from_date=${fromDate}&to_date=${toDate}`,

  // Admin Controls
  families: () => request<FamilySummary[]>('/families'),
  createFamily: (payload: { name: string; currency?: string; switch_to?: boolean }) =>
    request<FamilySummary>('/admin/families', { method: 'POST', body: JSON.stringify(payload) }),
  switchFamily: (household_id: string) =>
    request<{ message: string; household_id: string; household_name: string }>('/admin/switch-family', {
      method: 'POST',
      body: JSON.stringify({ household_id }),
    }),
  updateHousehold: (payload: { name?: string; currency?: string }) =>
    request<{ message: string; name: string; currency: string }>('/admin/household', {
      method: 'PUT',
      body: JSON.stringify(payload),
    }),
  auditLogs: (limit = 50) => request<AuditLog[]>(`/admin/audit-logs?limit=${limit}`),
  exportBackup: () => request<Record<string, any>>('/admin/backup'),
  resetDatabase: (payload: {
    reset_scope: 'transactions_only' | 'full_household';
    confirm_text: string;
    admin_password: string;
    create_backup: boolean;
  }) =>
    request<{
      message: string;
      reset_scope: string;
      deleted_counts: Record<string, number>;
      backup?: Record<string, any> | null;
    }>('/admin/reset-database', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  restoreBackup: (payload: { backup: Record<string, any>; replace_existing: boolean }) =>
    request<{
      message: string;
      restored_accounts: number;
      restored_transactions: number;
      restored_loans: number;
    }>('/admin/restore-backup', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  appReleases: (platform = 'android') => request<AppRelease[]>(`/admin/app-releases?platform=${platform}`),
  publishAppRelease: (payload: {
    platform: 'android' | 'ios';
    version_code: number;
    version_name: string;
    min_supported_version_code: number;
    is_mandatory: boolean;
    download_url: string;
    release_notes?: string;
  }) => request<AppRelease>('/admin/app-releases', { method: 'POST', body: JSON.stringify(payload) }),
  deactivateAppRelease: (releaseId: string) => request<void>(`/admin/app-releases/${releaseId}`, { method: 'DELETE' }),

  // Transactions
  transactions: (params: { type?: string; member_id?: string; category_id?: string; account_id?: string; month?: string; search?: string } = {}) => {
    const q = new URLSearchParams();
    if (params.type) q.append('type', params.type);
    if (params.member_id) q.append('member_id', params.member_id);
    if (params.category_id) q.append('category_id', params.category_id);
    if (params.account_id) q.append('account_id', params.account_id);
    if (params.month) q.append('month', params.month);
    if (params.search) q.append('search', params.search);
    const queryString = q.toString() ? `?${q.toString()}` : '';
    return request<Transaction[]>(`/transactions${queryString}`);
  },
  addTransaction: (payload: NewTransaction) =>
    request<Transaction>('/transactions', { method: 'POST', body: JSON.stringify(payload) }),
  batchTransactions: (items: NewTransaction[]) =>
    request<{ created_count: number; transactions: Transaction[] }>('/transactions/batch', {
      method: 'POST',
      body: JSON.stringify({ items }),
    }),
  editTransaction: (id: string, payload: Partial<NewTransaction>) =>
    request<Transaction>(`/transactions/${id}`, { method: 'PATCH', body: JSON.stringify(payload) }),
  deleteTransaction: (id: string) => request<void>(`/transactions/${id}`, { method: 'DELETE' }),
  exportCsvUrl: (month?: string) => `${API_BASE}/transactions/export/csv${month ? `?month=${month}` : ''}`,

  // Dashboard
  summary: (month?: string) => request<Summary>(`/dashboard/summary${month ? `?month=${month}` : ''}`),

  // Budgets
  budgets: () => request<Budget[]>('/budgets'),
  addBudget: (payload: { name: string; category_id?: string | null; monthly_limit: string | number }) =>
    request<Budget>('/budgets', { method: 'POST', body: JSON.stringify(payload) }),
  deleteBudget: (id: string) => request<void>(`/budgets/${id}`, { method: 'DELETE' }),

  // Savings Goals
  savingsGoals: () => request<SavingsGoal[]>('/savings-goals'),
  addSavingsGoal: (payload: { name: string; target_amount: string | number; current_amount?: string | number; notes?: string }) =>
    request<SavingsGoal>('/savings-goals', { method: 'POST', body: JSON.stringify(payload) }),
  contributeSavingsGoal: (id: string, amount: string | number) =>
    request<SavingsGoal>(`/savings-goals/${id}/contribute`, { method: 'POST', body: JSON.stringify({ amount }) }),
  deleteSavingsGoal: (id: string) => request<void>(`/savings-goals/${id}`, { method: 'DELETE' }),

  // Loans
  loans: () => request<Loan[]>('/loans'),
  addLoan: (payload: {
    person_name: string;
    loan_type: 'lent' | 'borrowed';
    principal_amount: string | number;
    account_id: string;
    member_id?: string | null;
    loan_date?: string;
    description?: string;
    due_date?: string;
  }) => request<Loan>('/loans', { method: 'POST', body: JSON.stringify(payload) }),
  recordLoanRepayment: (id: string, payload: { amount: string | number; account_id: string; member_id?: string | null; repayment_date?: string; notes?: string }) =>
    request<Loan>(`/loans/${id}/repayment`, { method: 'POST', body: JSON.stringify(payload) }),
  deleteLoan: (id: string) => request<void>(`/loans/${id}`, { method: 'DELETE' }),
};
