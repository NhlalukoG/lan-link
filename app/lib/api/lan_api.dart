import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'models.dart';

String fingerprintOf(X509Certificate cert) {
  final digest = sha256.convert(cert.der);
  return digest.bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');
}

class LanApi {
  LanApi({
    required this.host,
    required this.port,
    this.token,
    this.pinnedFingerprint,
    this.allowUnpinned = false,
  }) {
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..badCertificateCallback = (cert, hostName, port) {
        seenFingerprint = fingerprintOf(cert);
        final pinned = pinnedFingerprint;
        if (pinned == null || pinned.isEmpty) {
          return allowUnpinned;
        }
        return seenFingerprint == pinned;
      };
  }

  final String host;
  final int port;
  String? token;
  String? pinnedFingerprint;
  bool allowUnpinned;
  String? seenFingerprint;
  late final HttpClient _client;

  Uri httpUri(String path, [Map<String, String>? query]) {
    return Uri(
      scheme: 'https',
      host: host,
      port: port,
      path: path,
      queryParameters: query,
    );
  }

  Uri wsUri() {
    return Uri(
      scheme: 'wss',
      host: host,
      port: port,
      path: '/api/console/ws',
    );
  }

  HttpClient get client => _client;

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    final req = await _client.openUrl(method, httpUri(path, query));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (auth && token != null && token!.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final resp = await req.close().timeout(const Duration(seconds: 20));
    final raw = await resp.fold<List<int>>(<int>[], (p, e) => p..addAll(e));
    final text = utf8.decode(raw, allowMalformed: true);
    Map<String, dynamic> json = {};
    if (text.isNotEmpty) {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) json = decoded;
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(
        json['error'] as String? ?? 'HTTP ${resp.statusCode}',
        status: resp.statusCode,
      );
    }
    return json;
  }

  Future<HostStatus> status() async {
    return HostStatus.fromJson(await _json('GET', '/api/status', auth: false));
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final json = await _json(
      'POST',
      '/api/auth/login',
      auth: false,
      body: {'username': username, 'password': password},
    );
    token = json['token'] as String?;
    return json;
  }

  Future<void> logout() async {
    try {
      await _json('POST', '/api/auth/logout');
    } on ApiException {
      // still drop local token
    }
    token = null;
  }

  Future<bool> sessionOk() async {
    try {
      await _json('GET', '/api/auth/session');
      return true;
    } on ApiException {
      return false;
    }
  }

  Future<List<FileEntry>> listFiles(String path) async {
    final json = await _json('GET', '/api/files', query: {'path': path});
    final entries = json['entries'] as List<dynamic>? ?? const [];
    return entries
        .whereType<Map<String, dynamic>>()
        .map(FileEntry.fromJson)
        .toList();
  }

  Future<TextFileContent> readFile(String path) async {
    final json = await _json(
      'GET',
      '/api/files/content',
      query: {'path': path},
    );
    return TextFileContent.fromJson(
      json['file'] as Map<String, dynamic>? ?? const {},
    );
  }

  Future<TextFileContent> writeFile({
    required String path,
    required String content,
    required int mtimeMs,
  }) async {
    final json = await _json(
      'PUT',
      '/api/files/content',
      body: {'path': path, 'content': content, 'mtimeMs': mtimeMs},
    );
    return TextFileContent.fromJson(
      json['file'] as Map<String, dynamic>? ?? const {},
    );
  }

  Future<void> createEntry({
    required String path,
    required String name,
    required String kind,
  }) async {
    await _json(
      'POST',
      '/api/files',
      body: {'path': path, 'name': name, 'kind': kind},
    );
  }

  Future<void> renameEntry({required String from, required String to}) async {
    await _json('PATCH', '/api/files', body: {'from': from, 'to': to});
  }

  Future<void> trashFile(String path) async {
    await _json('DELETE', '/api/files', body: {'path': path});
  }

  Future<List<Map<String, dynamic>>> listTrash() async {
    final json = await _json('GET', '/api/files/trash');
    return (json['entries'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<void> restoreTrash(String id) async {
    await _json('POST', '/api/files/trash/restore', body: {'id': id});
  }

  Future<Uint8List> download(String path) async {
    final bytes = BytesBuilder(copy: false);
    await downloadToSink(
      path,
      (chunk) => bytes.add(chunk),
    );
    return bytes.takeBytes();
  }

  Future<void> downloadToSink(
    String path,
    void Function(List<int> chunk) onChunk, {
    void Function(int received, int total)? onProgress,
  }) async {
    await _downloadUri(
      httpUri('/api/files/download', {'path': path}),
      onChunk,
      auth: true,
      onProgress: onProgress,
    );
  }

  Future<Map<String, dynamic>> latestUpdate() async {
    return _json('GET', '/api/updates/latest', auth: false);
  }

  Future<void> downloadUpdate(
    String apkUrl,
    void Function(List<int> chunk) onChunk, {
    void Function(int received, int total)? onProgress,
  }) async {
    final path = apkUrl.startsWith('http')
        ? Uri.parse(apkUrl).path
        : apkUrl;
    await _downloadUri(
      httpUri(path),
      onChunk,
      auth: false,
      onProgress: onProgress,
    );
  }

  Future<void> _downloadUri(
    Uri uri,
    void Function(List<int> chunk) onChunk, {
    required bool auth,
    void Function(int received, int total)? onProgress,
  }) async {
    final req = await _client.getUrl(uri);
    if (auth && token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    final resp = await req.close().timeout(const Duration(minutes: 10));
    if (resp.statusCode != 200) {
      await resp.drain<void>();
      throw ApiException('Download failed', status: resp.statusCode);
    }
    final total = resp.contentLength;
    var received = 0;
    onProgress?.call(0, total);
    await for (final chunk in resp) {
      received += chunk.length;
      onChunk(chunk);
      onProgress?.call(received, total);
    }
  }

  Future<void> upload({
    required String directory,
    required String name,
    required List<int> bytes,
  }) async {
    final req = await _client.putUrl(
      httpUri('/api/files/upload', {'path': directory, 'name': name}),
    );
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    req.headers.set('X-Filename', name);
    req.headers.contentType = ContentType.binary;
    req.add(bytes);
    final resp = await req.close().timeout(const Duration(minutes: 5));
    await resp.drain<void>();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException('Upload failed', status: resp.statusCode);
    }
  }

  Future<List<RemoteSession>> listSessions() async {
    final json = await _json('GET', '/api/sessions');
    return (json['sessions'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RemoteSession.fromJson)
        .toList();
  }

  Future<void> revokeSession(String id) async {
    await _json('POST', '/api/sessions/revoke', body: {'id': id});
  }

  void close() => _client.close(force: true);
}
