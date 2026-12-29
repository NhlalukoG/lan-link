import 'dart:io';

class DaemonSupervisor {
  Process? _process;
  String? lastLog;

  String locateCli() {
    final envRoot = Platform.environment['LANLINK_ROOT'];
    final candidates = <String>[
      if (envRoot != null && envRoot.isNotEmpty) '$envRoot/lan-link',
      '/opt/lan-link/lan-link',
      '/usr/bin/lan-link',
    ];
    for (final start in [
      Directory.current,
      File(Platform.resolvedExecutable).parent,
    ]) {
      var dir = start;
      for (var i = 0; i < 8; i++) {
        candidates.add('${dir.path}/lan-link');
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    for (final path in candidates) {
      final file = File(path);
      final isFile =
          file.existsSync() && file.statSync().type == FileSystemEntityType.file;
      if (isFile) {
        return file.resolveSymbolicLinksSync();
      }
    }
    throw StateError('lan-link CLI not found');
  }

  String locateRoot() => File(locateCli()).parent.path;

  Future<bool> isListening({int port = 8743}) async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 400),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _hasUserUnit() async {
    final result = await Process.run(
      'systemctl',
      ['--user', 'cat', 'lan-link.service'],
    );
    return result.exitCode == 0;
  }

  Future<String> start({int port = 8743}) async {
    if (await isListening(port: port)) {
      return 'LanLink is already on';
    }
    if (await _hasUserUnit()) {
      final result = await Process.run(
        'systemctl',
        ['--user', 'start', 'lan-link.service'],
      );
      if (result.exitCode != 0) {
        throw StateError(
          'systemctl start failed: ${result.stderr}${result.stdout}',
        );
      }
    } else {
      final cli = locateCli();
      _process = await Process.start(
        cli,
        ['serve', '--port', '$port'],
        environment: {
          ...Platform.environment,
          'LANLINK_ROOT': locateRoot(),
        },
      );
      _process!.stdout.listen((_) {});
      _process!.stderr.listen((data) {
        lastLog = String.fromCharCodes(data);
      });
    }
    for (var i = 0; i < 25; i++) {
      if (await isListening(port: port)) {
        return 'LanLink is on';
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    throw StateError(lastLog ?? 'LanLink did not start on port $port');
  }

  Future<String> stop({int port = 8743}) async {
    if (await _hasUserUnit()) {
      final result = await Process.run(
        'systemctl',
        ['--user', 'stop', 'lan-link.service'],
      );
      if (result.exitCode != 0) {
        throw StateError(
          'systemctl stop failed: ${result.stderr}${result.stdout}',
        );
      }
    }
    _process?.kill();
    _process = null;
    for (var i = 0; i < 20; i++) {
      if (!await isListening(port: port)) {
        return 'LanLink is off';
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (await isListening(port: port)) {
      throw StateError('LanLink is still listening on port $port');
    }
    return 'LanLink is off';
  }

  Future<String> localToken() async {
    final path = '${Platform.environment['HOME']}/.config/lan-link/local.token';
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('local.token missing; turn LanLink on first');
    }
    return file.readAsStringSync().trim();
  }

  Future<String> runSetup({bool dryRun = false}) async {
    final cli = locateCli();
    final args = ['setup', if (dryRun) '--dry-run'];
    final result = await Process.run(cli, args);
    return '${result.stdout}${result.stderr}';
  }

  Future<String> statusJson() async {
    final result = await Process.run(locateCli(), ['status']);
    return '${result.stdout}${result.stderr}';
  }

  Future<String> publishApk({String notes = 'LanLink update'}) async {
    final apk =
        '${locateRoot()}/app/build/app/outputs/flutter-apk/app-debug.apk';
    if (!File(apk).existsSync()) {
      throw StateError('Build the APK first: $apk');
    }
    final result = await Process.run(
      locateCli(),
      ['publish-apk', apk, '--notes', notes],
    );
    if (result.exitCode != 0) {
      throw StateError('${result.stderr}${result.stdout}');
    }
    return '${result.stdout}${result.stderr}';
  }
}
