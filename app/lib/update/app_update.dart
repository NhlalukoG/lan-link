import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../api/session_store.dart';

const _minApkBytes = 100000;
const _installChannel = MethodChannel('lan_link/install');

class UpdateManifest {
  const UpdateManifest({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.releaseNotes,
    required this.size,
  });

  final int versionCode;
  final String versionName;
  final String apkUrl;
  final String releaseNotes;
  final int size;

  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    return UpdateManifest(
      versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
      versionName: json['versionName'] as String? ?? '',
      apkUrl: json['apkUrl'] as String? ?? '/api/updates/lan-link.apk',
      releaseNotes: json['releaseNotes'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class AppUpdateChecker {
  AppUpdateChecker({required this.api, required this.store});

  final LanApi api;
  final SessionStore store;

  Future<Directory> _updatesDir() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/updates');
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> cachedApk(int versionCode) async {
    final dir = await _updatesDir();
    return File('${dir.path}/lan-link-$versionCode.apk');
  }

  Future<File?> readyCache(int versionCode) async {
    final file = await cachedApk(versionCode);
    if (await file.exists() && await file.length() > _minApkBytes) {
      return file;
    }
    return null;
  }

  Future<int> currentVersionCode() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  Future<UpdateManifest?> check({bool ignoreSkip = false}) async {
    await cleanupInstalledCaches();
    final current = await currentVersionCode();
    UpdateManifest manifest;
    try {
      manifest = UpdateManifest.fromJson(await api.latestUpdate());
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
    if (manifest.versionCode <= current) {
      await cleanupInstalledCaches();
      return null;
    }
    if (!ignoreSkip && store.skippedUpdate >= manifest.versionCode) {
      return null;
    }
    return manifest;
  }

  Future<File> download(
    UpdateManifest manifest, {
    void Function(int received, int total)? onProgress,
  }) async {
    final cached = await readyCache(manifest.versionCode);
    if (cached != null) {
      final size = await cached.length();
      onProgress?.call(size, size);
      return cached;
    }
    final dest = await cachedApk(manifest.versionCode);
    final tmp = File('${dest.path}.part');
    if (await tmp.exists()) await tmp.delete();
    final sink = tmp.openWrite();
    try {
      await api.downloadUpdate(
        manifest.apkUrl,
        sink.add,
        onProgress: onProgress,
      );
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (!await tmp.exists() || await tmp.length() < _minApkBytes) {
      if (await tmp.exists()) await tmp.delete();
      throw const ApiException('Downloaded APK too small');
    }
    if (await dest.exists()) await dest.delete();
    await tmp.rename(dest.path);
    return dest;
  }

  Future<void> install(File apk) async {
    if (!Platform.isAndroid) {
      throw const ApiException('APK install is Android-only');
    }
    final allowed = await _installChannel.invokeMethod<bool>('canInstall') ?? false;
    if (!allowed) {
      await _installChannel.invokeMethod('openInstallSettings');
      throw const ApiException(
        'Allow install unknown apps for LanLink, then tap Install again',
      );
    }
    await _installChannel.invokeMethod('installApk', {'path': apk.path});
  }

  Future<void> cleanupInstalledCaches() async {
    final current = await currentVersionCode();
    final dir = await _updatesDir();
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final match = RegExp(r'^lan-link-(\d+)\.apk$').firstMatch(name);
      if (match != null) {
        final code = int.tryParse(match.group(1) ?? '') ?? 0;
        if (code <= current) await entity.delete();
      } else if (name.endsWith('.part')) {
        await entity.delete();
      }
    }
    if (store.skippedUpdate > 0 && store.skippedUpdate <= current) {
      await store.clearSkippedUpdate();
    }
  }
}
