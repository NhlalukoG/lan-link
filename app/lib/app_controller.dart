import 'package:flutter/foundation.dart';

import 'api/lan_api.dart';
import 'api/models.dart';
import 'api/session_store.dart';

class AppController extends ChangeNotifier {
  AppController({required this.store});

  final SessionStore store;
  LanApi? api;
  HostStatus? status;
  String? error;
  bool busy = false;

  bool get loggedIn => api?.token != null && api!.token!.isNotEmpty;

  Future<void> attach(LanApi next) async {
    api?.close();
    api = next;
    notifyListeners();
  }

  Future<HostStatus> probe() async {
    final current = api;
    if (current == null) {
      throw const ApiException('No host selected');
    }
    status = await current.status();
    notifyListeners();
    return status!;
  }

  Future<void> login(String username, String password) async {
    final current = api;
    if (current == null) throw const ApiException('No host selected');
    busy = true;
    error = null;
    notifyListeners();
    try {
      final json = await current.login(username, password);
      final fingerprint =
          (json['fingerprint'] as String?) ?? current.seenFingerprint ?? '';
      current.pinnedFingerprint = fingerprint;
      current.allowUnpinned = false;
      await store.saveSession(
        token: current.token ?? '',
        fingerprint: fingerprint,
        username: username,
      );
    } on ApiException catch (e) {
      error = e.message;
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> restore() async {
    final current = api;
    final token = store.token;
    if (current == null || token == null || token.isEmpty) return;
    current.token = token;
    current.pinnedFingerprint = store.fingerprint;
    current.allowUnpinned = false;
    final ok = await current.sessionOk();
    if (!ok) {
      current.token = null;
      await store.clearSession();
    }
    notifyListeners();
  }

  Future<void> logout() async {
    await api?.logout();
    await store.clearSession();
    notifyListeners();
  }
}
