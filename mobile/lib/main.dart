import 'package:flutter/material.dart';
import 'src/models/finance_models.dart';
import 'src/screens/auth_screen.dart';
import 'src/screens/home_shell.dart';
import 'src/screens/update_required_screen.dart';
import 'src/services/api_client.dart';
import 'src/services/platform_bridge.dart';
import 'src/state/app_store.dart';
import 'src/widgets/common_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FamilyFinanceApp());
}

class FamilyFinanceApp extends StatefulWidget {
  const FamilyFinanceApp({super.key});

  @override
  State<FamilyFinanceApp> createState() => _FamilyFinanceAppState();
}

class _FamilyFinanceAppState extends State<FamilyFinanceApp> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final ApiClient _api = ApiClient();
  late final AppStore _store;

  bool _initializing = true;
  bool _authenticated = false;
  AppVersionCheck? _pendingUpdate;
  bool _optionalDismissed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store = AppStore(_api);
    _api.onForceUpdateDetected = (info) {
      if (mounted) {
        setState(() {
          _pendingUpdate = info;
          _optionalDismissed = false;
        });
      }
    };
    _store.onUnauthorized = () async {
      if (mounted) {
        setState(() => _authenticated = false);
      }
    };
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAppUpdate(silent: true);
    }
  }

  Future<void> _bootstrap() async {
    final versionMeta = await PlatformBridge.getAppVersion();
    await _api.loadPersistedState(
      versionCode: versionMeta.versionCode,
      versionName: versionMeta.versionName,
    );

    await _checkAppUpdate(silent: true);

    if (_api.token != null && _api.token!.isNotEmpty) {
      await _store.refreshAll();
      if (_store.userProfile != null) {
        _authenticated = true;
      }
    }

    if (mounted) {
      setState(() => _initializing = false);
    }
  }

  Future<void> _checkAppUpdate({bool silent = false}) async {
    try {
      final info = await _api.checkVersion();
      if (!mounted) return;
      if (info.forceUpdate || info.updateAvailable) {
        setState(() {
          _pendingUpdate = info;
          if (!silent || info.forceUpdate) {
            _optionalDismissed = false;
          }
        });
      } else {
        setState(() => _pendingUpdate = null);
        if (!silent) {
          _messengerKey.currentState?.showSnackBar(
            SnackBar(
              content: Text('You are on the latest version (v${_api.appVersionName}).'),
              backgroundColor: AppColors.primary,
            ),
          );
        }
      }
    } on ApiException catch (e) {
      if (e.updateInfo != null && mounted) {
        setState(() {
          _pendingUpdate = e.updateInfo;
          _optionalDismissed = false;
        });
      } else if (!silent && mounted) {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.danger),
        );
      }
    } catch (_) {
      // Offline / sleeping server during silent boot check should not block app load.
    }
  }

  Future<void> _handleAuthenticated(String accessToken) async {
    await _api.saveToken(accessToken);
    await _store.refreshAll();
    if (mounted) {
      setState(() => _authenticated = _store.userProfile != null);
    }
  }

  Future<void> _handleLogout() async {
    await _api.saveToken(null);
    _store.clearData();
    if (mounted) {
      setState(() => _authenticated = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: _messengerKey,
      title: 'Family Finance 360',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
        ),
        scaffoldBackgroundColor: AppColors.bg,
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.cardBorder),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_initializing) {
      return const Scaffold(
        backgroundColor: AppColors.primaryDark,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 16),
              Text(
                'Loading Family Finance 360...',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    final upd = _pendingUpdate;
    if (upd != null && (upd.forceUpdate || (upd.updateAvailable && !_optionalDismissed))) {
      return UpdateRequiredScreen(
        updateInfo: upd,
        currentVersionName: _api.appVersionName,
        onRetryCheck: () => _checkAppUpdate(silent: false),
        onSkipOptional: upd.forceUpdate ? null : () => setState(() => _optionalDismissed = true),
      );
    }

    if (!_authenticated) {
      return AuthScreen(
        api: _api,
        onAuthenticated: _handleAuthenticated,
        onManualUpdateCheck: () => _checkAppUpdate(silent: false),
      );
    }

    final user = _store.userProfile;
    if (user != null && user.mustChangePassword) {
      return MandatoryPasswordChangeScreen(
        api: _api,
        fullName: user.fullName,
        onPasswordUpdated: () async {
          await _store.refreshAll();
          if (mounted) setState(() {});
        },
        onLogout: _handleLogout,
      );
    }

    return HomeShell(
      store: _store,
      onManualUpdateCheck: () => _checkAppUpdate(silent: false),
      onLogout: _handleLogout,
    );
  }
}
