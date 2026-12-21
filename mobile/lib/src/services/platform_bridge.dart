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

class OcrLine {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const OcrLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;
  double get height => (bottom - top).abs();

  factory OcrLine.fromMap(Map<dynamic, dynamic> map) => OcrLine(
        text: (map['text'] ?? '').toString(),
        left: (map['left'] as num?)?.toDouble() ?? 0.0,
        top: (map['top'] as num?)?.toDouble() ?? 0.0,
        right: (map['right'] as num?)?.toDouble() ?? 0.0,
        bottom: (map['bottom'] as num?)?.toDouble() ?? 0.0,
      );
}

class OcrScanResult {
  final double imageWidth;
  final double imageHeight;
  final String fullText;
  final List<OcrLine> lines;

  const OcrScanResult({
    required this.imageWidth,
    required this.imageHeight,
    required this.fullText,
    required this.lines,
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

  static Future<OcrScanResult?> pickAndScanScreenshot() async {
    final res = await _channel.invokeMapMethod<dynamic, dynamic>('pickAndScanScreenshot');
    if (res == null) return null;
    final rawLines = (res['lines'] as List?) ?? [];
    return OcrScanResult(
      imageWidth: (res['imageWidth'] as num?)?.toDouble() ?? 1080.0,
      imageHeight: (res['imageHeight'] as num?)?.toDouble() ?? 2400.0,
      fullText: (res['fullText'] ?? '').toString(),
      lines: rawLines
          .whereType<Map>()
          .map((e) => OcrLine.fromMap(e))
          .toList(),
    );
  }
}
