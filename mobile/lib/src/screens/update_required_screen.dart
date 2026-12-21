import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../services/platform_bridge.dart';
import '../widgets/common_widgets.dart';

class UpdateRequiredScreen extends StatefulWidget {
  final AppVersionCheck updateInfo;
  final String currentVersionName;
  final Future<void> Function() onRetryCheck;
  final VoidCallback? onSkipOptional;

  const UpdateRequiredScreen({
    super.key,
    required this.updateInfo,
    required this.currentVersionName,
    required this.onRetryCheck,
    this.onSkipOptional,
  });

  @override
  State<UpdateRequiredScreen> createState() => _UpdateRequiredScreenState();
}

class _UpdateRequiredScreenState extends State<UpdateRequiredScreen> {
  String? _statusNote;
  String? _errorText;
  bool _checking = false;

  Future<void> _openUpdateDownload() async {
    final url = widget.updateInfo.downloadUrl;
    if (url == null || url.trim().isEmpty) {
      setState(() => _errorText = 'Update download URL is missing. Contact the developer/admin.');
      return;
    }

    setState(() {
      _errorText = null;
      _statusNote =
          'Opening download page for Family Finance 360 v${widget.updateInfo.latestVersionName} in your browser. Install the updated APK and reopen the app.';
    });

    try {
      await PlatformBridge.openUrl(url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = 'Could not open browser ($e). Open: $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.updateInfo;
    final forced = info.forceUpdate;

    return PopScope(
      canPop: !forced,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SectionCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: forced ? AppColors.danger.withAlpha(25) : AppColors.primary.withAlpha(25),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            forced ? Icons.system_security_update : Icons.system_update,
                            size: 34,
                            color: forced ? AppColors.danger : AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        forced ? 'Mandatory App Update Required' : 'App Update Available',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF183326),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        forced
                            ? 'A newer version of Family Finance 360 was published by the developer. You must update before continuing.'
                            : 'A newer version of Family Finance 360 is ready with improvements.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.45),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6FAF7),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Installed version', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                                Text(
                                  'v${widget.currentVersionName} (#${info.currentVersionCode})',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Latest release', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                                Text(
                                  'v${info.latestVersionName} (#${info.latestVersionCode})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (info.releaseNotes != null && info.releaseNotes!.trim().isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "What's New:",
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF1E40AF)),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                info.releaseNotes!,
                                style: const TextStyle(fontSize: 12, color: Color(0xFF1E3A8A), height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_statusNote != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF4EE),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _statusNote!,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF1F5B3A)),
                          ),
                        ),
                      ],
                      if (_errorText != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF0F0),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFF3D5D8)),
                          ),
                          child: Text(
                            _errorText!,
                            style: const TextStyle(fontSize: 12, color: AppColors.danger),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _openUpdateDownload,
                        icon: const Icon(Icons.open_in_browser),
                        label: const Text('Download & Update App'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton.icon(
                        onPressed: _checking
                            ? null
                            : () async {
                                setState(() => _checking = true);
                                try {
                                  await widget.onRetryCheck();
                                } finally {
                                  if (mounted) setState(() => _checking = false);
                                }
                              },
                        icon: const Icon(Icons.refresh),
                        label: Text(_checking ? 'Checking...' : 'Re-check Version Status'),
                      ),
                      if (!forced && widget.onSkipOptional != null) ...[
                        TextButton(
                          onPressed: widget.onSkipOptional,
                          child: const Text('Remind Me Later'),
                        ),
                      ],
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
