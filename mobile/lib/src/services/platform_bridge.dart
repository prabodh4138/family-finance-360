import 'dart:async';
import 'package:flutter/services.dart';

class AppVersionMeta {
  final int versionCode;
  final String versionName;
  final String packageName;
  final String? filesDir;

  const AppVersionMeta({
    required this.versionCode,
    required this.versionName,
    required this.packageName,
    this.filesDir,
  });
}

class PlatformBridge {
  static const MethodChannel _channel = MethodChannel('com.familyfinance360.app/platform');

  static Future<AppVersionMeta> getAppVersion() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getVersionInfo');
      if (res != null) {
        return AppVersionMeta(
          versionCode: (res['versionCode'] as num?)?.toInt() ?? 1,
          versionName: (res['versionName'] as String?) ?? '1.0.0',
          packageName: (res['packageName'] as String?) ?? 'com.familyfinance360',
          filesDir: res['filesDir'] as String?,
        );
      }
    } catch (_) {
      // Fallback for unit/widget test environments without Android embedding.
    }
    return const AppVersionMeta(
      versionCode: 1,
      versionName: '1.0.0',
      packageName: 'com.familyfinance360',
    );
  }

  static Future<void> openUrl(String url) async {
    await _channel.invokeMethod('openUrl', {'url': url});
  }

  static Future<String?> saveAndShareFile({
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    return await _channel.invokeMethod<String>('saveAndShareFile', {
      'filename': filename,
      'content': content,
      'mimeType': mimeType,
    });
  }

  static Future<String?> pickJsonFile() async {
    return await _channel.invokeMethod<String>('pickJsonFile');
  }
}
