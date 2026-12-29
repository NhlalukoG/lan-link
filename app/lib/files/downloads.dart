import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const _channel = MethodChannel('lan_link/install');

String safeDownloadName(String name) {
  final trimmed = name.trim().replaceAll(RegExp(r'[\\/]+'), '_');
  if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') return 'download';
  return trimmed;
}

Future<String> publishToDownloads({
  required String name,
  required File source,
}) async {
  final safeName = safeDownloadName(name);
  if (Platform.isAndroid) {
    final saved = await _channel.invokeMethod<String>(
      'saveToDownloads',
      {'name': safeName, 'path': source.path},
    );
    return saved ?? 'Downloads/$safeName';
  }
  final downloads = await _linuxDownloadsDir();
  await downloads.create(recursive: true);
  final dest = await _uniqueFile(downloads, safeName);
  await source.copy(dest.path);
  return dest.path;
}

Future<Directory> _linuxDownloadsDir() async {
  final dir = await getDownloadsDirectory();
  if (dir != null) return dir;
  final home = Platform.environment['HOME'] ?? '';
  return Directory('$home/Downloads');
}

Future<File> _uniqueFile(Directory dir, String name) async {
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var candidate = File('${dir.path}/$name');
  var i = 1;
  while (await candidate.exists()) {
    candidate = File('${dir.path}/$stem ($i)$ext');
    i += 1;
  }
  return candidate;
}
