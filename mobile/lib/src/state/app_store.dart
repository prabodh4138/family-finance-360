import 'package:flutter/foundation.dart';
import '../models/finance_models.dart';
import '../services/api_client.dart';
import '../utils/formatters.dart';

class AppStore extends ChangeNotifier {
  final ApiClient api;

  UserMe? userProfile;
  List<FamilySummary> families = [];
  List<Member> members = [];
  List<AccountModel> accounts = [];
  List<CategoryModel> categories = [];
  List<TransactionItem> transactions = [];
  DashboardSummary? summary;
  List<BudgetItem> budgets = [];
  List<SavingsGoal> savingsGoals = [];
  List<LoanItem> loans = [];
  List<AuditLogItem> auditLogs = [];
  List<AppReleaseItem> appReleases = [];

  String selectedMonth = AppFormatters.ym(DateTime.now());
  String filterType = '';
  String filterMemberId = '';
  String filterCategoryId = '';
  String searchQuery = '';

  bool loading = false;
  String? errorMessage;

  AppStore(this.api);

  Future<void> Function()? onUnauthorized;

  void clearData() {
    userProfile = null;
    families = [];
    members = [];
    accounts = [];
    categories = [];
    transactions = [];
    summary = null;
    budgets = [];
    savingsGoals = [];
    loans = [];
    auditLogs = [];
    appReleases = [];
    errorMessage = null;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    loading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        api.me(),
        api.members(),
        api.accounts(),
        api.categories(),
        api.dashboardSummary(month: selectedMonth),
        api.budgets(),
        api.savingsGoals(),
        api.loans(),
        api.families().catchError((_) => <FamilySummary>[]),
      ]);
      userProfile = results[0] as UserMe;
      members = results[1] as List<Member>;
      accounts = results[2] as List<AccountModel>;
      categories = results[3] as List<CategoryModel>;
      summary = results[4] as DashboardSummary;
      budgets = results[5] as List<BudgetItem>;
      savingsGoals = results[6] as List<SavingsGoal>;
      loans = results[7] as List<LoanItem>;
      families = results[8] as List<FamilySummary>;

      await refreshTransactions(notify: false);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await api.saveToken(null);
        clearData();
        await onUnauthorized?.call();
        return;
      }
      errorMessage = e.message;
    } catch (e) {
      errorMessage = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshTransactions({bool notify = true}) async {
    try {
      transactions = await api.transactions(
        type: filterType.isEmpty ? null : filterType,
        memberId: filterMemberId.isEmpty ? null : filterMemberId,
        categoryId: filterCategoryId.isEmpty ? null : filterCategoryId,
        month: selectedMonth,
        search: searchQuery.trim().isEmpty ? null : searchQuery.trim(),
      );
      if (notify) notifyListeners();
    } catch (e) {
      errorMessage = e.toString();
      if (notify) notifyListeners();
    }
  }

  Future<void> loadAuditLogs() async {
    auditLogs = await api.auditLogs(limit: 50);
    notifyListeners();
  }

  Future<void> loadAppReleases() async {
    appReleases = await api.appReleases();
    notifyListeners();
  }
}
