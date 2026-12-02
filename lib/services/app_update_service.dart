import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Información de la versión instalada actualmente en el dispositivo.
class InstalledAppVersion {
  const InstalledAppVersion({
    required this.versionName,
    required this.buildNumber,
  });

  final String versionName;
  final int buildNumber;
}

/// Manifiesto remoto (`version.json`) publicado junto a cada GitHub Release.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.minRequiredBuild,
    required this.apkUrl,
    required this.notes,
  });

  final String latestVersion;
  final int latestBuild;
  final int minRequiredBuild;
  final String apkUrl;
  final String notes;

  bool isAvailableFor(int currentBuild) => latestBuild > currentBuild;

  bool isMandatoryFor(int currentBuild) =>
      isAvailableFor(currentBuild) && currentBuild < minRequiredBuild;

  static AppUpdateInfo? fromJson(Map<String, dynamic> map) {
    final latestVersion = (map['latestVersion'] as String?)?.trim() ?? '';
    final latestBuild = (map['latestBuild'] as num?)?.toInt() ?? 0;
    final minRequiredBuild = (map['minRequiredBuild'] as num?)?.toInt() ?? 1;
    final apkUrl = (map['apkUrl'] as String?)?.trim() ?? '';
    final notes = (map['notes'] as String?)?.trim() ?? '';
    if (latestVersion.isEmpty || latestBuild <= 0 || apkUrl.isEmpty) {
      return null;
    }
    return AppUpdateInfo(
      latestVersion: latestVersion,
      latestBuild: latestBuild,
      minRequiredBuild: minRequiredBuild,
      apkUrl: apkUrl,
      notes: notes,
    );
  }
}

enum ApkInstallResult {
  launched,
  needsPermission,
  failed,
}

/// Servicio offline-safe de verificación, descarga e instalación de actualizaciones
/// desde GitHub Releases (`Gusthere/h20_live`) sin depender de Google Play.
class AppUpdateService {
  const AppUpdateService._();

  static const String githubRepo = 'Gusthere/h20_live';
  static const String manifestUrl =
      'https://github.com/$githubRepo/releases/latest/download/version.json';

  static const MethodChannel _channel = MethodChannel('h2o_live/app_updater');

  static bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Obtiene la versión instalada del APK en Android (fallback seguro en tests/desktop).
  static Future<InstalledAppVersion> getInstalledVersion() async {
    if (!_isAndroid) {
      return const InstalledAppVersion(versionName: '1.0.0', buildNumber: 1);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersion',
      );
      return InstalledAppVersion(
        versionName: (raw?['versionName'] as String?) ?? '1.0.0',
        buildNumber: (raw?['buildNumber'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return const InstalledAppVersion(versionName: '1.0.0', buildNumber: 1);
    }
  }

  /// Consulta `version.json` en GitHub Releases con timeout corto (nunca bloquea ni
  /// lanza excepciones sin conexión).
  static Future<AppUpdateInfo?> fetchLatestManifest({
    http.Client? client,
    String? customUrl,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final response = await httpClient
          .get(Uri.parse(customUrl ?? manifestUrl))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      return AppUpdateInfo.fromJson(decoded);
    } catch (_) {
      return null;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  /// Retorna [AppUpdateInfo] solo si hay una versión más reciente que la instalada.
  static Future<AppUpdateInfo?> checkForUpdate({http.Client? client}) async {
    final installed = await getInstalledVersion();
    final remote = await fetchLatestManifest(client: client);
    if (remote == null || !remote.isAvailableFor(installed.buildNumber)) {
      return null;
    }
    return remote;
  }

  /// Descarga el APK a caché temporal (`updates/`) reportando progreso `[0.0..1.0]`
  /// y abre el instalador nativo de Android.
  static Future<ApkInstallResult> downloadAndInstall(
    AppUpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    if (!_isAndroid) return ApkInstallResult.failed;

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(info.apkUrl));
      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 25));
      if (streamed.statusCode != 200) return ApkInstallResult.failed;

      final cacheDir = await getTemporaryDirectory();
      final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
      if (!await updatesDir.exists()) {
        await updatesDir.create(recursive: true);
      }

      final apkFile = File(p.join(updatesDir.path, 'h2o-live-update.apk'));
      final sink = apkFile.openWrite();
      final totalBytes = streamed.contentLength ?? 0;
      var receivedBytes = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0 && onProgress != null) {
          onProgress((receivedBytes / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      if (!await apkFile.exists() || await apkFile.length() == 0) {
        return ApkInstallResult.failed;
      }

      final status = await _channel.invokeMethod<String>('installApk', {
        'filePath': apkFile.path,
      });
      return switch (status) {
        'launched' => ApkInstallResult.launched,
        'needs_permission' => ApkInstallResult.needsPermission,
        _ => ApkInstallResult.failed,
      };
    } catch (_) {
      return ApkInstallResult.failed;
    } finally {
      client.close();
    }
  }

  /// Limpia APKs temporales descargados previamente para no ocupar espacio.
  static Future<void> cleanupOldApks() async {
    if (!_isAndroid) return;
    try {
      final cacheDir = await getTemporaryDirectory();
      final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
      if (await updatesDir.exists()) {
        await updatesDir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
