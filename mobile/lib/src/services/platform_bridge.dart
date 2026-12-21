import 'dart:async';
import 'dart:io';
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

  static Future<String> downloadApk(
    String url, {
    required void Function(double progress) onProgress,
  }) async {
    final meta = await getAppVersion();
    final baseDir = meta.filesDir ?? Directory.systemTemp.path;
    final updateDir = Directory('$baseDir/updates');
    if (!await updateDir.exists()) {
      await updateDir.create(recursive: true);
    }
    final targetPath = '${updateDir.path}/family-finance-360-update.apk';
    final file = File(targetPath);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final uri = Uri.parse(url);
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('APK download failed with HTTP ${resp.statusCode}');
      }

      final totalBytes = resp.contentLength;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in resp) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            onProgress((received / totalBytes).clamp(0.0, 1.0));
          } else {
            onProgress(0.5);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      onProgress(1.0);
      return targetPath;
    } finally {
      client.close();
    }
  }

  static Future<String> installApk(String filePath) async {
    final res = await _channel.invokeMethod<String>('installApk', {'path': filePath});
    return res ?? 'launched';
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
