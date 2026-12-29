class ApiException implements Exception {
  const ApiException(this.message, {this.status = 0});

  final String message;
  final int status;

  @override
  String toString() => message;
}

class HostStatus {
  const HostStatus({
    required this.hostname,
    required this.user,
    required this.home,
    required this.port,
    required this.fingerprint,
    required this.addresses,
    required this.version,
  });

  final String hostname;
  final String user;
  final String home;
  final int port;
  final String fingerprint;
  final List<String> addresses;
  final String version;

  factory HostStatus.fromJson(Map<String, dynamic> json) {
    return HostStatus(
      hostname: json['hostname'] as String? ?? '',
      user: json['user'] as String? ?? '',
      home: json['home'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 8743,
      fingerprint: json['fingerprint'] as String? ?? '',
      addresses: (json['addresses'] as List<dynamic>? ?? const [])
          .map((e) => '$e')
          .toList(),
      version: json['version'] as String? ?? '',
    );
  }
}

class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.kind,
    required this.size,
    required this.mtimeMs,
    required this.editable,
    required this.denied,
    required this.hidden,
  });

  final String name;
  final String path;
  final String kind;
  final int size;
  final int mtimeMs;
  final bool editable;
  final bool denied;
  final bool hidden;

  bool get isDirectory => kind == 'directory';

  factory FileEntry.fromJson(Map<String, dynamic> json) {
    return FileEntry(
      name: json['name'] as String? ?? '',
      path: json['path'] as String? ?? '',
      kind: json['kind'] as String? ?? 'other',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mtimeMs: (json['mtimeMs'] as num?)?.toInt() ?? 0,
      editable: json['editable'] == true,
      denied: json['denied'] == true,
      hidden: json['hidden'] == true,
    );
  }
}

class TextFileContent {
  const TextFileContent({
    required this.path,
    required this.name,
    required this.content,
    required this.size,
    required this.mtimeMs,
  });

  final String path;
  final String name;
  final String content;
  final int size;
  final int mtimeMs;

  factory TextFileContent.fromJson(Map<String, dynamic> json) {
    return TextFileContent(
      path: json['path'] as String? ?? '',
      name: json['name'] as String? ?? '',
      content: json['content'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mtimeMs: (json['mtimeMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class RemoteSession {
  const RemoteSession({
    required this.id,
    required this.user,
    required this.clientIp,
    required this.userAgent,
    required this.local,
  });

  final String id;
  final String user;
  final String clientIp;
  final String userAgent;
  final bool local;

  factory RemoteSession.fromJson(Map<String, dynamic> json) {
    return RemoteSession(
      id: json['id'] as String? ?? '',
      user: json['user'] as String? ?? '',
      clientIp: json['clientIp'] as String? ?? '',
      userAgent: json['userAgent'] as String? ?? '',
      local: json['local'] == true,
    );
  }
}

class DiscoveredHost {
  const DiscoveredHost({
    required this.hostname,
    required this.address,
    required this.port,
  });

  final String hostname;
  final String address;
  final int port;
}
