import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:family_finance_360_mobile/src/models/finance_models.dart';
import 'package:family_finance_360_mobile/src/screens/update_required_screen.dart';
import 'package:family_finance_360_mobile/src/utils/formatters.dart';

void main() {
  test('AppFormatters formats INR amounts safely', () {
    expect(AppFormatters.money(1500), contains('1,500.00'));
    expect(AppFormatters.money('30150.5'), contains('30,150.50'));
    expect(AppFormatters.toDouble('42.75'), 42.75);
    expect(AppFormatters.toDouble(null), 0.0);
  });

  test('AppVersionCheck parses mandatory and optional flags cleanly', () {
    final mandatory = AppVersionCheck.fromJson({
      'platform': 'android',
      'current_version_code': 1,
      'latest_version_code': 2,
      'latest_version_name': '1.1.0',
      'min_supported_version_code': 2,
      'update_available': true,
      'force_update': true,
      'download_url': 'https://example.com/ff360-v1.1.0.apk',
      'release_notes': 'Critical sync update',
    });

    expect(mandatory.forceUpdate, isTrue);
    expect(mandatory.updateAvailable, isTrue);
    expect(mandatory.latestVersionName, '1.1.0');
    expect(mandatory.releaseNotes, 'Critical sync update');
  });

  testWidgets('UpdateRequiredScreen blocks skip button on mandatory update', (tester) async {
    var skipped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateRequiredScreen(
          updateInfo: const AppVersionCheck(
            platform: 'android',
            currentVersionCode: 1,
            latestVersionCode: 2,
            latestVersionName: '1.1.0',
            minSupportedVersionCode: 2,
            updateAvailable: true,
            forceUpdate: true,
            downloadUrl: 'https://example.com/app.apk',
            releaseNotes: 'Mandatory upgrade required.',
          ),
          currentVersionName: '1.0.0',
          onRetryCheck: () async {},
          onSkipOptional: () => skipped = true,
        ),
      ),
    );

    expect(find.text('Mandatory App Update Required'), findsOneWidget);
    expect(find.textContaining('v1.1.0'), findsWidgets);
    expect(find.text('Remind Me Later'), findsNothing);
    expect(skipped, isFalse);
  });

  testWidgets('UpdateRequiredScreen shows Remind Me Later on optional update', (tester) async {
    var skipped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateRequiredScreen(
          updateInfo: const AppVersionCheck(
            platform: 'android',
            currentVersionCode: 1,
            latestVersionCode: 2,
            latestVersionName: '1.0.1',
            minSupportedVersionCode: 1,
            updateAvailable: true,
            forceUpdate: false,
            downloadUrl: 'https://example.com/app.apk',
            releaseNotes: 'Optional UI polish.',
          ),
          currentVersionName: '1.0.0',
          onRetryCheck: () async {},
          onSkipOptional: () => skipped = true,
        ),
      ),
    );

    expect(find.text('App Update Available'), findsOneWidget);
    expect(find.text('Remind Me Later'), findsOneWidget);
    await tester.ensureVisible(find.text('Remind Me Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remind Me Later'));
    await tester.pump();
    expect(skipped, isTrue);
  });
}
