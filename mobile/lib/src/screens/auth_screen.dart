import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../widgets/common_widgets.dart';

enum _AuthMode { login, register, forgot }

enum _ForgotStep { email, otp, password }

class AuthScreen extends StatefulWidget {
  final ApiClient api;
  final Future<void> Function(String accessToken) onAuthenticated;
  final Future<void> Function() onManualUpdateCheck;

  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onManualUpdateCheck,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  _AuthMode _mode = _AuthMode.login;
  _ForgotStep _forgotStep = _ForgotStep.email;

  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _householdCtrl = TextEditingController(text: 'My Family');

  final _otpCtrl = TextEditingController();
  final _forgotNewPassCtrl = TextEditingController();
  final _forgotConfirmPassCtrl = TextEditingController();

  bool _busy = false;
  bool _obscurePass = true;
  String? _error;
  String? _forgotNotice;
  String? _devOtp;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _householdCtrl.dispose();
    _otpCtrl.dispose();
    _forgotNewPassCtrl.dispose();
    _forgotConfirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitAuth() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (email.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Please enter email and password.');
      return;
    }
    if (_mode == _AuthMode.register && pass.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = _mode == _AuthMode.register
          ? await widget.api.register(
              email: email,
              fullName: _nameCtrl.text.trim(),
              password: pass,
              householdName: _householdCtrl.text.trim(),
            )
          : await widget.api.login(email, pass);
      await widget.onAuthenticated(result.accessToken);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestOtp() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Please enter your registered email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _forgotNotice = null;
      _devOtp = null;
    });
    try {
      final res = await widget.api.forgotPassword(email);
      if (!mounted) return;
      setState(() {
        _forgotStep = _ForgotStep.otp;
        _forgotNotice = res.message;
        _devOtp = res.devOtp;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _error = 'Please enter the 6-digit OTP code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await widget.api.verifyResetOtp(_emailCtrl.text.trim(), otp);
      if (!mounted) return;
      setState(() {
        _forgotStep = _ForgotStep.password;
        _forgotNotice = msg;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _completeResetWithOtp() async {
    final p1 = _forgotNewPassCtrl.text;
    final p2 = _forgotConfirmPassCtrl.text;
    if (p1.length < 6) {
      setState(() => _error = 'New password must be at least 6 characters.');
      return;
    }
    if (p1 != p2) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.api.resetPasswordWithOtp(
        _emailCtrl.text.trim(),
        _otpCtrl.text.trim(),
        p1,
      );
      await widget.onAuthenticated(res.accessToken);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openServerSettings() async {
    final ctrl = TextEditingController(text: widget.api.baseUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Server & App Updates'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Current App Version: v${widget.api.appVersionName} (Build #${widget.api.appVersionCode})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Backend API Base URL',
                hintText: ApiClient.defaultCloudBaseUrl,
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Cloud default: https://family-finance-360-backend.onrender.com/api/v1\nEmulator local PC: http://10.0.2.2:8000/api/v1',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await widget.api.resetBaseUrl();
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) showAppMessage(context, 'Reset to Cloud Server URL.');
            },
            child: const Text('Cloud Default'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await widget.onManualUpdateCheck();
            },
            child: const Text('Check Update'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isNotEmpty) {
                await widget.api.setBaseUrl(ctrl.text.trim());
              }
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) showAppMessage(context, 'Server URL saved.');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SectionCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDFF4E6),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.account_balance_wallet, color: AppColors.primary),
                        ),
                        IconButton(
                          tooltip: 'Server & Update Settings',
                          onPressed: _openServerSettings,
                          icon: const Icon(Icons.settings_outlined, color: AppColors.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'YOUR HOUSEHOLD, IN BALANCE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        color: Color(0xFF548268),
                      ),
                    ),
                    const SizedBox(height: 4),
                    RichText(
                      text: const TextSpan(
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF193729),
                        ),
                        children: [
                          TextSpan(text: 'Family Finance '),
                          TextSpan(text: '360', style: TextStyle(color: Color(0xFF3A9361))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Android Household Ledger, Bank Statements, Transfers & Loans in INR (₹).',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                    const SizedBox(height: 16),
                    if (_mode == _AuthMode.login)
                      _bannerBox(
                        '💡 Family Member Login: Enter the email & password assigned by your Family Admin.',
                        const Color(0xFFEAF4EE),
                        const Color(0xFFC7E5D2),
                        const Color(0xFF1F5B3A),
                      )
                    else if (_mode == _AuthMode.register)
                      _bannerBox(
                        '👑 Admin Registration: Creates a new family workspace as Family Administrator.',
                        const Color(0xFFFEF7E7),
                        const Color(0xFFF6DEB3),
                        const Color(0xFF7A4E09),
                      )
                    else
                      _bannerBox(
                        '🔐 Password Recovery via Email OTP: Verify your registered email with a 6-digit OTP to reset your password.',
                        const Color(0xFFEFF6FF),
                        const Color(0xFFBFDBFE),
                        const Color(0xFF1E40AF),
                      ),
                    const SizedBox(height: 16),
                    if (_mode == _AuthMode.forgot)
                      _buildForgotForm()
                    else
                      _buildLoginRegisterForm(),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _error = null;
                          _forgotNotice = null;
                          _devOtp = null;
                          if (_mode == _AuthMode.forgot) {
                            _mode = _AuthMode.login;
                          } else {
                            _mode = _mode == _AuthMode.register
                                ? _AuthMode.login
                                : _AuthMode.register;
                          }
                        });
                      },
                      child: Text(
                        _mode == _AuthMode.forgot
                            ? '← Back to Sign in'
                            : _mode == _AuthMode.register
                                ? 'Already registered or invited? Sign in'
                                : 'New family setup? Create family account',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'v${widget.api.appVersionName} (#${widget.api.appVersionCode}) · Neon Cloud PostgreSQL',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 10, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bannerBox(String text, Color bg, Color border, Color fg) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: fg, height: 1.4)),
    );
  }

  Widget _buildLoginRegisterForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mode == _AuthMode.register) ...[
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Your Full Name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _householdCtrl,
            decoration: const InputDecoration(
              labelText: 'Family / Household Name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email Address',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _passCtrl,
          obscureText: _obscurePass,
          decoration: InputDecoration(
            labelText: 'Password',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscurePass = !_obscurePass),
              icon: Icon(_obscurePass ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            ),
          ),
        ),
        if (_mode == _AuthMode.login)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                setState(() {
                  _mode = _AuthMode.forgot;
                  _forgotStep = _ForgotStep.email;
                  _otpCtrl.clear();
                  _forgotNewPassCtrl.clear();
                  _forgotConfirmPassCtrl.clear();
                  _forgotNotice = null;
                  _devOtp = null;
                  _error = null;
                });
              },
              child: const Text('Forgot password? Reset via Email OTP', style: TextStyle(fontSize: 12)),
            ),
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          _bannerBox(_error!, const Color(0xFFFFF0F0), const Color(0xFFF3D5D8), AppColors.danger),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _submitAuth,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(
            _busy
                ? 'Please wait...'
                : _mode == _AuthMode.register
                    ? 'Create Household Workspace'
                    : 'Sign In Securely',
          ),
        ),
      ],
    );
  }

  Widget _buildForgotForm() {
    if (_forgotStep == _ForgotStep.email) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Registered Email Address',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            _bannerBox(_error!, const Color(0xFFFFF0F0), const Color(0xFFF3D5D8), AppColors.danger),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _requestOtp,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(_busy ? 'Sending OTP...' : 'Send 6-Digit OTP to Email'),
          ),
        ],
      );
    }

    if (_forgotStep == _ForgotStep.otp) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_forgotNotice != null)
            _bannerBox(
              _forgotNotice!,
              _devOtp != null ? const Color(0xFFFEF7E7) : const Color(0xFFEAF4EE),
              _devOtp != null ? const Color(0xFFF6DEB3) : const Color(0xFFC7E5D2),
              _devOtp != null ? const Color(0xFF7A4E09) : const Color(0xFF1F5B3A),
            ),
          if (_devOtp != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => setState(() => _otpCtrl.text = _devOtp!),
              child: Text('Auto-fill Dev OTP ($_devOtp)'),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _otpCtrl,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 6),
            decoration: const InputDecoration(
              labelText: 'Enter 6-Digit OTP',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            _bannerBox(_error!, const Color(0xFFFFF0F0), const Color(0xFFF3D5D8), AppColors.danger),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _verifyOtp,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(_busy ? 'Verifying...' : 'Verify OTP & Continue'),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(onPressed: _busy ? null : _requestOtp, child: const Text('Resend OTP')),
              TextButton(
                onPressed: () => setState(() {
                  _forgotStep = _ForgotStep.email;
                  _error = null;
                }),
                child: const Text('Change Email'),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_forgotNotice != null)
          _bannerBox('✅ $_forgotNotice', const Color(0xFFEAF4EE), const Color(0xFFC7E5D2), const Color(0xFF1F5B3A)),
        const SizedBox(height: 12),
        TextField(
          controller: _forgotNewPassCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New Password (min 6 characters)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _forgotConfirmPassCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Confirm New Password',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          _bannerBox(_error!, const Color(0xFFFFF0F0), const Color(0xFFF3D5D8), AppColors.danger),
        ],
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _busy ? null : _completeResetWithOtp,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(_busy ? 'Resetting...' : 'Reset Password & Sign In'),
        ),
      ],
    );
  }
}

class MandatoryPasswordChangeScreen extends StatefulWidget {
  final ApiClient api;
  final String fullName;
  final VoidCallback onPasswordUpdated;
  final Future<void> Function() onLogout;

  const MandatoryPasswordChangeScreen({
    super.key,
    required this.api,
    required this.fullName,
    required this.onPasswordUpdated,
    required this.onLogout,
  });

  @override
  State<MandatoryPasswordChangeScreen> createState() => _MandatoryPasswordChangeScreenState();
}

class _MandatoryPasswordChangeScreenState extends State<MandatoryPasswordChangeScreen> {
  final _pass1Ctrl = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pass1Ctrl.dispose();
    _pass2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pass1Ctrl.text.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    if (_pass1Ctrl.text != _pass2Ctrl.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.changePassword(_pass1Ctrl.text);
      widget.onPasswordUpdated();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.primaryDark,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SectionCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        '🔐 Password Change Required',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Welcome ${widget.fullName}! Your account uses a temporary or reset password. Choose a personal password before accessing the app.',
                        style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _pass1Ctrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'New Password (min 6 chars)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pass2Ctrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Confirm New Password',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: widget.onLogout,
                            child: const Text('Sign Out'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy ? null : _submit,
                              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                              child: Text(_busy ? 'Saving...' : 'Set Password & Continue'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
