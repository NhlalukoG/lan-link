import 'dart:async';

import 'package:flutter/foundation.dart';

import 'daemon_supervisor.dart';

/// Shared daemon on/off state for the Linux window and the top-bar tray.
class HostRuntime extends ChangeNotifier {
  HostRuntime({DaemonSupervisor? supervisor})
      : supervisor = supervisor ?? DaemonSupervisor();

  final DaemonSupervisor supervisor;
  bool running = false;
  bool busy = false;
  String? error;
  Timer? _poll;

  String get tooltip => running
      ? 'LanLink is on — open the menu to turn it off'
      : 'LanLink is off — open the menu to turn it on';

  Future<void> startWatching() async {
    await refresh();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(refresh());
    });
  }

  Future<void> refresh() async {
    final next = await supervisor.isListening();
    if (next == running && error == null) return;
    running = next;
    if (running) error = null;
    notifyListeners();
  }

  Future<String> setEnabled(bool enabled) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final message = enabled ? await supervisor.start() : await supervisor.stop();
      running = await supervisor.isListening();
      return message;
    } catch (e) {
      error = '$e';
      running = await supervisor.isListening();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String> toggle() => setEnabled(!running);

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
