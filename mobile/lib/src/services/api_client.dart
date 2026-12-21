import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/finance_models.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final AppVersionCheck? updateInfo;

  ApiException(this.message, {this.statusCode, this.updateInfo});

  @override
  String toString() => message;
}

class ApiClient {
  static const String defaultCloudBaseUrl =
      'https://family-finance-360-backend.onrender.com/api/v1';
  static const String _prefsTokenKey = 'ff360_access_token';
  static const String _prefsBaseUrlKey = 'ff360_api_base_url';

  String _baseUrl = defaultCloudBaseUrl;
  String? _token;
  int appVersionCode = 1;
  String appVersionName = '1.0.0';
  void Function(AppVersionCheck updateInfo)? onForceUpdateDetected;

  String get baseUrl => _baseUrl;
  String? get token => _token;

  Future<void> loadPersistedState({int versionCode = 1, String versionName = '1.0.0'}) async {
    appVersionCode = versionCode;
    appVersionName = versionName;
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_prefsTokenKey);
    final savedUrl = prefs.getString(_prefsBaseUrlKey);
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      _baseUrl = _normalizeBaseUrl(savedUrl);
    }
  }

  Future<void> setBaseUrl(String rawUrl) async {
    final normalized = _normalizeBaseUrl(rawUrl);
    _baseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsBaseUrlKey, normalized);
  }

  Future<void> resetBaseUrl() async {
    _baseUrl = defaultCloudBaseUrl;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsBaseUrlKey);
  }

  Future<void> saveToken(String? newToken) async {
    _token = newToken;
    final prefs = await SharedPreferences.getInstance();
    if (newToken == null) {
      await prefs.remove(_prefsTokenKey);
    } else {
      await prefs.setString(_prefsTokenKey, newToken);
    }
  }

  String _normalizeBaseUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!trimmed.endsWith('/api/v1')) {
      trimmed = '$trimmed/api/v1';
    }
    return trimmed;
  }

  Map<String, String> _headers({bool jsonContent = true}) => {
        if (jsonContent) 'Content-Type': 'application/json',
        if (_token != null && _token!.isNotEmpty) 'Authorization': 'Bearer $_token',
        'X-App-Platform': 'android',
        'X-App-Version-Code': '$appVersionCode',
      };

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool expectRawText = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    late http.Response response;
    try {
      final req = http.Request(method, uri);
      req.headers.addAll(_headers(jsonContent: body != null));
      if (body != null) {
        req.body = jsonEncode(body);
      }
      final streamed = await req.send().timeout(const Duration(seconds: 45));
      response = await http.Response.fromStream(streamed);
    } catch (e) {
      throw ApiException(
        'Cannot reach server ($_baseUrl). Note: Render free servers take ~30-50s to wake up. Please retry.',
      );
    }

    if (response.statusCode == 426) {
      final parsed = _tryDecodeJson(response.body);
      AppVersionCheck? info;
      if (parsed is Map<String, dynamic> && parsed['update_info'] is Map<String, dynamic>) {
        info = AppVersionCheck.fromJson(parsed['update_info'] as Map<String, dynamic>);
        onForceUpdateDetected?.call(info);
      }
      final msg = (parsed is Map<String, dynamic> ? parsed['detail'] : null)?.toString() ??
          'Mandatory app update required.';
      throw ApiException(msg, statusCode: 426, updateInfo: info);
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final parsed = _tryDecodeJson(response.body);
      final detail = (parsed is Map<String, dynamic> ? parsed['detail'] : null)?.toString();
      throw ApiException(
        detail ?? 'Request failed (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode == 204 || response.body.isEmpty) {
      return null;
    }
    if (expectRawText) {
      return response.body;
    }
    return jsonDecode(response.body);
  }

  dynamic _tryDecodeJson(String source) {
    try {
      return jsonDecode(source);
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------------
  // App Version / Mandatory Update Check
  // -------------------------------------------------------------
  Future<AppVersionCheck> checkVersion() async {
    final res = await _send(
      'GET',
      '/app/version-check?platform=android&current_version_code=$appVersionCode',
    );
    return AppVersionCheck.fromJson(res as Map<String, dynamic>);
  }

  Future<List<AppReleaseItem>> appReleases() async {
    final list = await _send('GET', '/admin/app-releases?platform=android') as List;
    return list.map((e) => AppReleaseItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<AppReleaseItem> publishAppRelease({
    required int versionCode,
    required String versionName,
    required int minSupportedVersionCode,
    required bool isMandatory,
    required String downloadUrl,
    String? releaseNotes,
  }) async {
    final res = await _send('POST', '/admin/app-releases', body: {
      'platform': 'android',
      'version_code': versionCode,
      'version_name': versionName,
      'min_supported_version_code': minSupportedVersionCode,
      'is_mandatory': isMandatory,
      'download_url': downloadUrl,
      if (releaseNotes != null && releaseNotes.isNotEmpty) 'release_notes': releaseNotes,
    });
    return AppReleaseItem.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deactivateAppRelease(String releaseId) async {
    await _send('DELETE', '/admin/app-releases/$releaseId');
  }

  // -------------------------------------------------------------
  // Auth & OTP Password Recovery
  // -------------------------------------------------------------
  Future<AuthTokenResult> login(String email, String password) async {
    final res = await _send('POST', '/auth/login', body: {
      'email': email.trim(),
      'password': password,
    });
    return AuthTokenResult.fromJson(res as Map<String, dynamic>);
  }

  Future<AuthTokenResult> register({
    required String email,
    required String fullName,
    required String password,
    String? householdName,
  }) async {
    final res = await _send('POST', '/auth/register', body: {
      'email': email.trim(),
      'full_name': fullName.trim(),
      'password': password,
      if (householdName != null && householdName.trim().isNotEmpty)
        'household_name': householdName.trim(),
    });
    return AuthTokenResult.fromJson(res as Map<String, dynamic>);
  }

  Future<UserMe> me() async {
    final res = await _send('GET', '/auth/me');
    return UserMe.fromJson(res as Map<String, dynamic>);
  }

  Future<void> changePassword(String newPassword) async {
    await _send('POST', '/auth/change-password', body: {'new_password': newPassword});
  }

  Future<ForgotPasswordResult> forgotPassword(String email) async {
    final res = await _send('POST', '/auth/forgot-password', body: {'email': email.trim()});
    return ForgotPasswordResult.fromJson(res as Map<String, dynamic>);
  }

  Future<String> verifyResetOtp(String email, String otp) async {
    final res = await _send('POST', '/auth/verify-reset-otp', body: {
      'email': email.trim(),
      'otp': otp.trim(),
    });
    return (res as Map<String, dynamic>)['message'] as String;
  }

  Future<AuthTokenResult> resetPasswordWithOtp(
    String email,
    String otp,
    String newPassword,
  ) async {
    final res = await _send('POST', '/auth/reset-password-otp', body: {
      'email': email.trim(),
      'otp': otp.trim(),
      'new_password': newPassword,
    });
    return AuthTokenResult.fromJson(res as Map<String, dynamic>);
  }

  // -------------------------------------------------------------
  // Categories
  // -------------------------------------------------------------
  Future<List<CategoryModel>> categories() async {
    final list = await _send('GET', '/categories') as List;
    return list.map((e) => CategoryModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CategoryModel> addCategory(String name, String transactionType) async {
    final res = await _send('POST', '/categories', body: {
      'name': name.trim(),
      'transaction_type': transactionType,
    });
    return CategoryModel.fromJson(res as Map<String, dynamic>);
  }

  // -------------------------------------------------------------
  // Families & Members
  // -------------------------------------------------------------
  Future<List<FamilySummary>> families() async {
    final list = await _send('GET', '/families') as List;
    return list.map((e) => FamilySummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<FamilySummary> createFamily(String name, {String currency = 'INR', bool switchTo = false}) async {
    final res = await _send('POST', '/admin/families', body: {
      'name': name.trim(),
      'currency': currency.toUpperCase(),
      'switch_to': switchTo,
    });
    return FamilySummary.fromJson(res as Map<String, dynamic>);
  }

  Future<String> switchFamily(String householdId) async {
    final res = await _send('POST', '/admin/switch-family', body: {'household_id': householdId});
    return (res as Map<String, dynamic>)['message'] as String;
  }

  Future<List<Member>> members() async {
    final list = await _send('GET', '/members') as List;
    return list.map((e) => Member.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Member> addMember({
    required String name,
    required String relationshipLabel,
    String? email,
    String role = 'member',
    String? householdId,
    String? initialPassword,
    String? initialAccountName,
    String initialAccountType = 'bank',
    String initialAccountBalance = '0.00',
  }) async {
    final res = await _send('POST', '/members', body: {
      'name': name.trim(),
      'relationship_label': relationshipLabel,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      'role': role,
      if (householdId != null && householdId.isNotEmpty) 'household_id': householdId,
      if (initialPassword != null && initialPassword.trim().isNotEmpty)
        'initial_password': initialPassword.trim(),
      if (initialAccountName != null && initialAccountName.trim().isNotEmpty) ...{
        'initial_account_name': initialAccountName.trim(),
        'initial_account_type': initialAccountType,
        'initial_account_balance': initialAccountBalance,
      },
    });
    return Member.fromJson(res as Map<String, dynamic>);
  }

  Future<Member> updateMember(
    String memberId, {
    String? name,
    String? relationshipLabel,
    String? email,
    String? role,
  }) async {
    final res = await _send('PUT', '/members/$memberId', body: {
      if (name != null) 'name': name.trim(),
      'relationship_label': ?relationshipLabel,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      'role': ?role,
    });
    return Member.fromJson(res as Map<String, dynamic>);
  }

  Future<String> resetMemberPassword(String memberId, String newPassword) async {
    final res = await _send('POST', '/members/$memberId/reset-password', body: {
      'new_password': newPassword,
    });
    return (res as Map<String, dynamic>)['message'] as String;
  }

  Future<void> deleteMember(String memberId) async {
    await _send('DELETE', '/members/$memberId');
  }

  // -------------------------------------------------------------
  // Accounts, Transfers & Bank Statements
  // -------------------------------------------------------------
  Future<List<AccountModel>> accounts() async {
    final list = await _send('GET', '/accounts') as List;
    return list.map((e) => AccountModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<AccountModel> addAccount({
    required String name,
    required String accountType,
    required String openingBalance,
    String? memberId,
  }) async {
    final res = await _send('POST', '/accounts', body: {
      'name': name.trim(),
      'account_type': accountType,
      'opening_balance': openingBalance,
      'member_id': memberId,
    });
    return AccountModel.fromJson(res as Map<String, dynamic>);
  }

  Future<AccountModel> updateAccount(
    String accountId, {
    required String name,
    required String accountType,
    required String openingBalance,
    String? memberId,
  }) async {
    final res = await _send('PUT', '/accounts/$accountId', body: {
      'name': name.trim(),
      'account_type': accountType,
      'opening_balance': openingBalance,
      'member_id': memberId ?? '',
    });
    return AccountModel.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deleteAccount(String accountId) async {
    await _send('DELETE', '/accounts/$accountId');
  }

  Future<String> transferFunds({
    required String fromAccountId,
    required String toAccountId,
    required String amount,
    required String description,
    required String transactionDateIso,
    String? memberId,
  }) async {
    final res = await _send('POST', '/accounts/transfer', body: {
      'from_account_id': fromAccountId,
      'to_account_id': toAccountId,
      'amount': amount,
      'description': description,
      'transaction_date': transactionDateIso,
      'member_id': memberId,
    });
    return (res as Map<String, dynamic>)['message'] as String;
  }

  Future<AccountStatement> getStatement(
    String accountId,
    String fromDate,
    String toDate,
  ) async {
    final res = await _send(
      'GET',
      '/accounts/$accountId/statement?from_date=$fromDate&to_date=$toDate',
    );
    return AccountStatement.fromJson(res as Map<String, dynamic>);
  }

  Future<String> exportStatementCsv(
    String accountId,
    String fromDate,
    String toDate,
  ) async {
    final raw = await _send(
      'GET',
      '/accounts/$accountId/statement/export/csv?from_date=$fromDate&to_date=$toDate',
      expectRawText: true,
    );
    return raw as String;
  }

  // -------------------------------------------------------------
  // Transactions & Analytics
  // -------------------------------------------------------------
  Future<List<TransactionItem>> transactions({
    String? type,
    String? memberId,
    String? categoryId,
    String? month,
    String? search,
  }) async {
    final params = <String, String>{};
    if (type != null && type.isNotEmpty) params['type'] = type;
    if (memberId != null && memberId.isNotEmpty) params['member_id'] = memberId;
    if (categoryId != null && categoryId.isNotEmpty) params['category_id'] = categoryId;
    if (month != null && month.isNotEmpty) params['month'] = month;
    if (search != null && search.isNotEmpty) params['search'] = search;
    final query = Uri(queryParameters: params).query;
    final path = query.isEmpty ? '/transactions' : '/transactions?$query';
    final list = await _send('GET', path) as List;
    return list.map((e) => TransactionItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<TransactionItem> addTransaction({
    required String accountId,
    String? memberId,
    String? categoryId,
    required String transactionType,
    required String amount,
    required String description,
    required String transactionDateIso,
    required String clientRequestId,
  }) async {
    final res = await _send('POST', '/transactions', body: {
      'account_id': accountId,
      'member_id': memberId,
      'category_id': categoryId,
      'transaction_type': transactionType,
      'amount': amount,
      'description': description.trim(),
      'transaction_date': transactionDateIso,
      'client_request_id': clientRequestId,
    });
    return TransactionItem.fromJson(res as Map<String, dynamic>);
  }

  Future<int> addTransactionsBatch(List<Map<String, dynamic>> items) async {
    final res = await _send('POST', '/transactions/batch', body: {'items': items});
    return ((res as Map<String, dynamic>)['created_count'] as num?)?.toInt() ?? items.length;
  }

  Future<TransactionItem> editTransaction(
    String id, {
    required String accountId,
    String? memberId,
    String? categoryId,
    required String transactionType,
    required String amount,
    required String description,
    required String transactionDateIso,
  }) async {
    final res = await _send('PATCH', '/transactions/$id', body: {
      'account_id': accountId,
      'member_id': memberId,
      'category_id': categoryId,
      'transaction_type': transactionType,
      'amount': amount,
      'description': description.trim(),
      'transaction_date': transactionDateIso,
    });
    return TransactionItem.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deleteTransaction(String id) async {
    await _send('DELETE', '/transactions/$id');
  }

  Future<String> exportTransactionsCsv({String? month}) async {
    final path = month != null && month.isNotEmpty
        ? '/transactions/export/csv?month=$month'
        : '/transactions/export/csv';
    final raw = await _send('GET', path, expectRawText: true);
    return raw as String;
  }

  Future<DashboardSummary> dashboardSummary({String? month}) async {
    final path = month != null && month.isNotEmpty
        ? '/dashboard/summary?month=$month'
        : '/dashboard/summary';
    final res = await _send('GET', path);
    return DashboardSummary.fromJson(res as Map<String, dynamic>);
  }

  // -------------------------------------------------------------
  // Budgets, Savings Goals & Loans
  // -------------------------------------------------------------
  Future<List<BudgetItem>> budgets() async {
    final list = await _send('GET', '/budgets') as List;
    return list.map((e) => BudgetItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> addBudget({
    required String name,
    String? categoryId,
    required String monthlyLimit,
  }) async {
    await _send('POST', '/budgets', body: {
      'name': name.trim(),
      'category_id': categoryId,
      'monthly_limit': monthlyLimit,
    });
  }

  Future<void> deleteBudget(String id) async {
    await _send('DELETE', '/budgets/$id');
  }

  Future<List<SavingsGoal>> savingsGoals() async {
    final list = await _send('GET', '/savings-goals') as List;
    return list.map((e) => SavingsGoal.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> addSavingsGoal({
    required String name,
    required String targetAmount,
    String currentAmount = '0.00',
    String? notes,
  }) async {
    await _send('POST', '/savings-goals', body: {
      'name': name.trim(),
      'target_amount': targetAmount,
      'current_amount': currentAmount,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
  }

  Future<void> contributeSavingsGoal(String id, String amount) async {
    await _send('POST', '/savings-goals/$id/contribute', body: {'amount': amount});
  }

  Future<void> deleteSavingsGoal(String id) async {
    await _send('DELETE', '/savings-goals/$id');
  }

  Future<List<LoanItem>> loans() async {
    final list = await _send('GET', '/loans') as List;
    return list.map((e) => LoanItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> addLoan({
    required String personName,
    required String loanType,
    required String principalAmount,
    required String accountId,
    String? memberId,
    String? loanDateIso,
    String? dueDateIso,
    String? description,
  }) async {
    await _send('POST', '/loans', body: {
      'person_name': personName.trim(),
      'loan_type': loanType,
      'principal_amount': principalAmount,
      'account_id': accountId,
      'member_id': memberId,
      'loan_date': ?loanDateIso,
      'due_date': ?dueDateIso,
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
    });
  }

  Future<void> recordLoanRepayment(
    String loanId, {
    required String amount,
    required String accountId,
    String? memberId,
    String? repaymentDateIso,
    String? notes,
  }) async {
    await _send('POST', '/loans/$loanId/repayment', body: {
      'amount': amount,
      'account_id': accountId,
      'member_id': memberId,
      'repayment_date': ?repaymentDateIso,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
  }

  Future<void> deleteLoan(String id) async {
    await _send('DELETE', '/loans/$id');
  }

  // -------------------------------------------------------------
  // Admin Controls: Household, Audit Logs, Backup/Reset/Restore
  // -------------------------------------------------------------
  Future<void> updateHousehold(String name, String currency) async {
    await _send('PUT', '/admin/household', body: {
      'name': name.trim(),
      'currency': currency.trim().toUpperCase(),
    });
  }

  Future<List<AuditLogItem>> auditLogs({int limit = 50}) async {
    final list = await _send('GET', '/admin/audit-logs?limit=$limit') as List;
    return list.map((e) => AuditLogItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Map<String, dynamic>> exportBackup() async {
    final res = await _send('GET', '/admin/backup');
    return res as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resetDatabase({
    required String resetScope,
    required String confirmText,
    required String adminPassword,
  }) async {
    final res = await _send('POST', '/admin/reset-database', body: {
      'reset_scope': resetScope,
      'confirm_text': confirmText,
      'admin_password': adminPassword,
      'create_backup': true,
    });
    return res as Map<String, dynamic>;
  }

  Future<String> restoreBackup(Map<String, dynamic> backup) async {
    final res = await _send('POST', '/admin/restore-backup', body: {
      'backup': backup,
      'replace_existing': true,
    });
    return (res as Map<String, dynamic>)['message'] as String;
  }
}
