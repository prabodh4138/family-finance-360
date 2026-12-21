import '../utils/formatters.dart';

class UserMe {
  final String id;
  final String email;
  final String fullName;
  final String role;
  final String householdId;
  final String householdName;
  final String currency;
  final String? memberId;
  final String? memberName;
  final bool mustChangePassword;

  const UserMe({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    required this.householdId,
    required this.householdName,
    required this.currency,
    this.memberId,
    this.memberName,
    this.mustChangePassword = false,
  });

  bool get isAdmin => role == 'admin';

  factory UserMe.fromJson(Map<String, dynamic> j) => UserMe(
        id: j['id'] as String,
        email: j['email'] as String,
        fullName: j['full_name'] as String,
        role: (j['role'] as String?) ?? 'member',
        householdId: j['household_id'] as String,
        householdName: j['household_name'] as String,
        currency: (j['currency'] as String?) ?? 'INR',
        memberId: j['member_id'] as String?,
        memberName: j['member_name'] as String?,
        mustChangePassword: (j['must_change_password'] as bool?) ?? false,
      );
}

class AuthTokenResult {
  final String accessToken;
  final bool mustChangePassword;
  const AuthTokenResult(this.accessToken, this.mustChangePassword);

  factory AuthTokenResult.fromJson(Map<String, dynamic> j) => AuthTokenResult(
        j['access_token'] as String,
        (j['must_change_password'] as bool?) ?? false,
      );
}

class ForgotPasswordResult {
  final String message;
  final String email;
  final int expiresInMinutes;
  final String deliveryMode;
  final String? devOtp;

  const ForgotPasswordResult({
    required this.message,
    required this.email,
    required this.expiresInMinutes,
    required this.deliveryMode,
    this.devOtp,
  });

  factory ForgotPasswordResult.fromJson(Map<String, dynamic> j) =>
      ForgotPasswordResult(
        message: j['message'] as String,
        email: j['email'] as String,
        expiresInMinutes: (j['expires_in_minutes'] as num?)?.toInt() ?? 10,
        deliveryMode: (j['delivery_mode'] as String?) ?? 'smtp',
        devOtp: j['dev_otp'] as String?,
      );
}

class AppVersionCheck {
  final String platform;
  final int currentVersionCode;
  final int latestVersionCode;
  final String latestVersionName;
  final int minSupportedVersionCode;
  final bool updateAvailable;
  final bool forceUpdate;
  final String? downloadUrl;
  final String? releaseNotes;
  final String? publishedAt;

  const AppVersionCheck({
    required this.platform,
    required this.currentVersionCode,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.minSupportedVersionCode,
    required this.updateAvailable,
    required this.forceUpdate,
    this.downloadUrl,
    this.releaseNotes,
    this.publishedAt,
  });

  factory AppVersionCheck.fromJson(Map<String, dynamic> j) => AppVersionCheck(
        platform: (j['platform'] as String?) ?? 'android',
        currentVersionCode: (j['current_version_code'] as num?)?.toInt() ?? 1,
        latestVersionCode: (j['latest_version_code'] as num?)?.toInt() ?? 1,
        latestVersionName: (j['latest_version_name'] as String?) ?? '1.0.0',
        minSupportedVersionCode:
            (j['min_supported_version_code'] as num?)?.toInt() ?? 1,
        updateAvailable: (j['update_available'] as bool?) ?? false,
        forceUpdate: (j['force_update'] as bool?) ?? false,
        downloadUrl: j['download_url'] as String?,
        releaseNotes: j['release_notes'] as String?,
        publishedAt: j['published_at']?.toString(),
      );
}

class AppReleaseItem {
  final String id;
  final String platform;
  final int versionCode;
  final String versionName;
  final int minSupportedVersionCode;
  final bool isMandatory;
  final String downloadUrl;
  final String? releaseNotes;
  final String? publishedByEmail;
  final bool isActive;
  final String createdAt;

  const AppReleaseItem({
    required this.id,
    required this.platform,
    required this.versionCode,
    required this.versionName,
    required this.minSupportedVersionCode,
    required this.isMandatory,
    required this.downloadUrl,
    this.releaseNotes,
    this.publishedByEmail,
    required this.isActive,
    required this.createdAt,
  });

  factory AppReleaseItem.fromJson(Map<String, dynamic> j) => AppReleaseItem(
        id: j['id'] as String,
        platform: (j['platform'] as String?) ?? 'android',
        versionCode: (j['version_code'] as num).toInt(),
        versionName: j['version_name'] as String,
        minSupportedVersionCode:
            (j['min_supported_version_code'] as num?)?.toInt() ?? 1,
        isMandatory: (j['is_mandatory'] as bool?) ?? true,
        downloadUrl: j['download_url'] as String,
        releaseNotes: j['release_notes'] as String?,
        publishedByEmail: j['published_by_email'] as String?,
        isActive: (j['is_active'] as bool?) ?? true,
        createdAt: j['created_at'].toString(),
      );
}

class FamilySummary {
  final String id;
  final String name;
  final String currency;
  final int memberCount;
  final int accountCount;
  final bool isActiveWorkspace;

  const FamilySummary({
    required this.id,
    required this.name,
    required this.currency,
    required this.memberCount,
    required this.accountCount,
    required this.isActiveWorkspace,
  });

  factory FamilySummary.fromJson(Map<String, dynamic> j) => FamilySummary(
        id: j['id'] as String,
        name: j['name'] as String,
        currency: (j['currency'] as String?) ?? 'INR',
        memberCount: (j['member_count'] as num?)?.toInt() ?? 0,
        accountCount: (j['account_count'] as num?)?.toInt() ?? 0,
        isActiveWorkspace: (j['is_active_workspace'] as bool?) ?? false,
      );
}

class Member {
  final String id;
  final String name;
  final String relationshipLabel;
  final String? email;
  final String role;
  final String? userId;
  final String? householdId;
  final String? householdName;
  final bool canLogin;
  final bool isActive;
  final int accountCount;
  final double totalBalance;

  const Member({
    required this.id,
    required this.name,
    required this.relationshipLabel,
    this.email,
    required this.role,
    this.userId,
    this.householdId,
    this.householdName,
    this.canLogin = false,
    this.isActive = true,
    this.accountCount = 0,
    this.totalBalance = 0.0,
  });

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        id: j['id'] as String,
        name: j['name'] as String,
        relationshipLabel: (j['relationship_label'] as String?) ?? 'Other',
        email: j['email'] as String?,
        role: (j['role'] as String?) ?? 'member',
        userId: j['user_id'] as String?,
        householdId: j['household_id'] as String?,
        householdName: j['household_name'] as String?,
        canLogin: (j['can_login'] as bool?) ?? false,
        isActive: (j['is_active'] as bool?) ?? true,
        accountCount: (j['account_count'] as num?)?.toInt() ?? 0,
        totalBalance: AppFormatters.toDouble(j['total_balance']),
      );
}

class AccountModel {
  final String id;
  final String name;
  final String accountType;
  final double openingBalance;
  final double currentBalance;
  final String? memberId;
  final String? memberName;
  final bool isActive;

  const AccountModel({
    required this.id,
    required this.name,
    required this.accountType,
    required this.openingBalance,
    required this.currentBalance,
    this.memberId,
    this.memberName,
    this.isActive = true,
  });

  factory AccountModel.fromJson(Map<String, dynamic> j) => AccountModel(
        id: j['id'] as String,
        name: j['name'] as String,
        accountType: (j['account_type'] as String?) ?? 'bank',
        openingBalance: AppFormatters.toDouble(j['opening_balance']),
        currentBalance: AppFormatters.toDouble(j['current_balance']),
        memberId: j['member_id'] as String?,
        memberName: j['member_name'] as String?,
        isActive: (j['is_active'] as bool?) ?? true,
      );
}

class CategoryModel {
  final String id;
  final String name;
  final String transactionType;
  final bool isActive;

  const CategoryModel({
    required this.id,
    required this.name,
    required this.transactionType,
    this.isActive = true,
  });

  factory CategoryModel.fromJson(Map<String, dynamic> j) => CategoryModel(
        id: j['id'] as String,
        name: j['name'] as String,
        transactionType: (j['transaction_type'] as String?) ?? 'expense',
        isActive: (j['is_active'] as bool?) ?? true,
      );
}

class TransactionItem {
  final String id;
  final String accountId;
  final String? accountName;
  final String? memberId;
  final String? memberName;
  final String? categoryId;
  final String? categoryName;
  final String? transferAccountId;
  final String? transferAccountName;
  final String? direction;
  final String? loanId;
  final String transactionType;
  final double amount;
  final String description;
  final String transactionDate;

  const TransactionItem({
    required this.id,
    required this.accountId,
    this.accountName,
    this.memberId,
    this.memberName,
    this.categoryId,
    this.categoryName,
    this.transferAccountId,
    this.transferAccountName,
    this.direction,
    this.loanId,
    required this.transactionType,
    required this.amount,
    required this.description,
    required this.transactionDate,
  });

  factory TransactionItem.fromJson(Map<String, dynamic> j) => TransactionItem(
        id: j['id'] as String,
        accountId: j['account_id'] as String,
        accountName: j['account_name'] as String?,
        memberId: j['member_id'] as String?,
        memberName: j['member_name'] as String?,
        categoryId: j['category_id'] as String?,
        categoryName: j['category_name'] as String?,
        transferAccountId: j['transfer_account_id'] as String?,
        transferAccountName: j['transfer_account_name'] as String?,
        direction: j['direction'] as String?,
        loanId: j['loan_id'] as String?,
        transactionType: (j['transaction_type'] as String?) ?? 'expense',
        amount: AppFormatters.toDouble(j['amount']),
        description: (j['description'] as String?) ?? '',
        transactionDate: j['transaction_date'].toString(),
      );
}

class CategoryBreakdown {
  final String categoryName;
  final double totalAmount;
  final String transactionType;
  final double percentage;

  const CategoryBreakdown({
    required this.categoryName,
    required this.totalAmount,
    required this.transactionType,
    required this.percentage,
  });

  factory CategoryBreakdown.fromJson(Map<String, dynamic> j) =>
      CategoryBreakdown(
        categoryName: j['category_name'] as String,
        totalAmount: AppFormatters.toDouble(j['total_amount']),
        transactionType: (j['transaction_type'] as String?) ?? 'expense',
        percentage: (j['percentage'] as num?)?.toDouble() ?? 0.0,
      );
}

class MonthlyTrend {
  final String month;
  final double income;
  final double expense;
  final double savings;

  const MonthlyTrend({
    required this.month,
    required this.income,
    required this.expense,
    required this.savings,
  });

  factory MonthlyTrend.fromJson(Map<String, dynamic> j) => MonthlyTrend(
        month: j['month'] as String,
        income: AppFormatters.toDouble(j['income']),
        expense: AppFormatters.toDouble(j['expense']),
        savings: AppFormatters.toDouble(j['savings']),
      );
}

class MemberBalance {
  final String? memberId;
  final String memberName;
  final String relationshipLabel;
  final String role;
  final String? email;
  final double totalBalance;
  final int accountCount;
  final List<AccountModel> accounts;

  const MemberBalance({
    this.memberId,
    required this.memberName,
    required this.relationshipLabel,
    required this.role,
    this.email,
    required this.totalBalance,
    required this.accountCount,
    required this.accounts,
  });

  factory MemberBalance.fromJson(Map<String, dynamic> j) => MemberBalance(
        memberId: j['member_id'] as String?,
        memberName: j['member_name'] as String,
        relationshipLabel: (j['relationship_label'] as String?) ?? 'Other',
        role: (j['role'] as String?) ?? 'member',
        email: j['email'] as String?,
        totalBalance: AppFormatters.toDouble(j['total_balance']),
        accountCount: (j['account_count'] as num?)?.toInt() ?? 0,
        accounts: ((j['accounts'] as List?) ?? [])
            .map((e) => AccountModel.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class DashboardSummary {
  final double combinedBalance;
  final List<MemberBalance> memberBalances;
  final double totalIncome;
  final double totalExpenses;
  final double netSavings;
  final int transactionCount;
  final List<CategoryBreakdown> categoryBreakdown;
  final List<MonthlyTrend> monthlyTrend;

  const DashboardSummary({
    required this.combinedBalance,
    required this.memberBalances,
    required this.totalIncome,
    required this.totalExpenses,
    required this.netSavings,
    required this.transactionCount,
    required this.categoryBreakdown,
    required this.monthlyTrend,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> j) => DashboardSummary(
        combinedBalance: AppFormatters.toDouble(j['combined_balance']),
        memberBalances: ((j['member_balances'] as List?) ?? [])
            .map((e) => MemberBalance.fromJson(e as Map<String, dynamic>))
            .toList(),
        totalIncome: AppFormatters.toDouble(j['total_income']),
        totalExpenses: AppFormatters.toDouble(j['total_expenses']),
        netSavings: AppFormatters.toDouble(j['net_savings']),
        transactionCount: (j['transaction_count'] as num?)?.toInt() ?? 0,
        categoryBreakdown: ((j['category_breakdown'] as List?) ?? [])
            .map((e) => CategoryBreakdown.fromJson(e as Map<String, dynamic>))
            .toList(),
        monthlyTrend: ((j['monthly_trend'] as List?) ?? [])
            .map((e) => MonthlyTrend.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class StatementEntry {
  final String id;
  final String transactionDate;
  final String description;
  final String entryType;
  final double amount;
  final double debitAmount;
  final double creditAmount;
  final double runningBalance;
  final String? categoryName;
  final String? memberName;
  final String? transferAccountName;

  const StatementEntry({
    required this.id,
    required this.transactionDate,
    required this.description,
    required this.entryType,
    required this.amount,
    required this.debitAmount,
    required this.creditAmount,
    required this.runningBalance,
    this.categoryName,
    this.memberName,
    this.transferAccountName,
  });

  factory StatementEntry.fromJson(Map<String, dynamic> j) => StatementEntry(
        id: j['id'] as String,
        transactionDate: j['transaction_date'].toString(),
        description: (j['description'] as String?) ?? '',
        entryType: (j['entry_type'] as String?) ?? 'debit',
        amount: AppFormatters.toDouble(j['amount']),
        debitAmount: AppFormatters.toDouble(j['debit_amount']),
        creditAmount: AppFormatters.toDouble(j['credit_amount']),
        runningBalance: AppFormatters.toDouble(j['running_balance']),
        categoryName: j['category_name'] as String?,
        memberName: j['member_name'] as String?,
        transferAccountName: j['transfer_account_name'] as String?,
      );
}

class AccountStatement {
  final String accountId;
  final String accountName;
  final String accountType;
  final String fromDate;
  final String toDate;
  final double openingBalance;
  final double totalCredits;
  final double totalDebits;
  final double closingBalance;
  final int transactionCount;
  final List<StatementEntry> entries;

  const AccountStatement({
    required this.accountId,
    required this.accountName,
    required this.accountType,
    required this.fromDate,
    required this.toDate,
    required this.openingBalance,
    required this.totalCredits,
    required this.totalDebits,
    required this.closingBalance,
    required this.transactionCount,
    required this.entries,
  });

  factory AccountStatement.fromJson(Map<String, dynamic> j) => AccountStatement(
        accountId: j['account_id'] as String,
        accountName: j['account_name'] as String,
        accountType: (j['account_type'] as String?) ?? 'bank',
        fromDate: j['from_date'] as String,
        toDate: j['to_date'] as String,
        openingBalance: AppFormatters.toDouble(j['opening_balance']),
        totalCredits: AppFormatters.toDouble(j['total_credits']),
        totalDebits: AppFormatters.toDouble(j['total_debits']),
        closingBalance: AppFormatters.toDouble(j['closing_balance']),
        transactionCount: (j['transaction_count'] as num?)?.toInt() ?? 0,
        entries: ((j['entries'] as List?) ?? [])
            .map((e) => StatementEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class BudgetItem {
  final String id;
  final String name;
  final String? categoryId;
  final String? categoryName;
  final double monthlyLimit;
  final double spentAmount;
  final String? month;
  final bool isActive;

  const BudgetItem({
    required this.id,
    required this.name,
    this.categoryId,
    this.categoryName,
    required this.monthlyLimit,
    required this.spentAmount,
    this.month,
    this.isActive = true,
  });

  factory BudgetItem.fromJson(Map<String, dynamic> j) => BudgetItem(
        id: j['id'] as String,
        name: j['name'] as String,
        categoryId: j['category_id'] as String?,
        categoryName: j['category_name'] as String?,
        monthlyLimit: AppFormatters.toDouble(j['monthly_limit']),
        spentAmount: AppFormatters.toDouble(j['spent_amount']),
        month: j['month'] as String?,
        isActive: (j['is_active'] as bool?) ?? true,
      );
}

class SavingsGoal {
  final String id;
  final String name;
  final double targetAmount;
  final double currentAmount;
  final String? targetDate;
  final String? notes;
  final bool isCompleted;

  const SavingsGoal({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.currentAmount,
    this.targetDate,
    this.notes,
    this.isCompleted = false,
  });

  factory SavingsGoal.fromJson(Map<String, dynamic> j) => SavingsGoal(
        id: j['id'] as String,
        name: j['name'] as String,
        targetAmount: AppFormatters.toDouble(j['target_amount']),
        currentAmount: AppFormatters.toDouble(j['current_amount']),
        targetDate: j['target_date']?.toString(),
        notes: j['notes'] as String?,
        isCompleted: (j['is_completed'] as bool?) ?? false,
      );
}

class LoanItem {
  final String id;
  final String personName;
  final String loanType;
  final double principalAmount;
  final double repaidAmount;
  final double remainingAmount;
  final String? accountId;
  final String? accountName;
  final String? memberId;
  final String? memberName;
  final String? loanDate;
  final String? dueDate;
  final String? description;
  final bool isSettled;
  final String? createdAt;

  const LoanItem({
    required this.id,
    required this.personName,
    required this.loanType,
    required this.principalAmount,
    required this.repaidAmount,
    required this.remainingAmount,
    this.accountId,
    this.accountName,
    this.memberId,
    this.memberName,
    this.loanDate,
    this.dueDate,
    this.description,
    this.isSettled = false,
    this.createdAt,
  });

  factory LoanItem.fromJson(Map<String, dynamic> j) => LoanItem(
        id: j['id'] as String,
        personName: j['person_name'] as String,
        loanType: (j['loan_type'] as String?) ?? 'lent',
        principalAmount: AppFormatters.toDouble(j['principal_amount']),
        repaidAmount: AppFormatters.toDouble(j['repaid_amount']),
        remainingAmount: AppFormatters.toDouble(j['remaining_amount']),
        accountId: j['account_id'] as String?,
        accountName: j['account_name'] as String?,
        memberId: j['member_id'] as String?,
        memberName: j['member_name'] as String?,
        loanDate: j['loan_date']?.toString(),
        dueDate: j['due_date']?.toString(),
        description: j['description'] as String?,
        isSettled: (j['is_settled'] as bool?) ?? false,
        createdAt: j['created_at']?.toString(),
      );
}

class AuditLogItem {
  final String id;
  final String actorUserId;
  final String? actorName;
  final String entityType;
  final String entityId;
  final String action;
  final String? details;
  final String createdAt;

  const AuditLogItem({
    required this.id,
    required this.actorUserId,
    this.actorName,
    required this.entityType,
    required this.entityId,
    required this.action,
    this.details,
    required this.createdAt,
  });

  factory AuditLogItem.fromJson(Map<String, dynamic> j) => AuditLogItem(
        id: j['id'] as String,
        actorUserId: j['actor_user_id'] as String,
        actorName: j['actor_name'] as String?,
        entityType: j['entity_type'] as String,
        entityId: j['entity_id'] as String,
        action: j['action'] as String,
        details: j['details'] as String?,
        createdAt: j['created_at'].toString(),
      );
}
