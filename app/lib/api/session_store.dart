import 'package:shared_preferences/shared_preferences.dart';

class SessionStore {
  SessionStore(this._prefs);

  final SharedPreferences _prefs;

  static const _host = 'lanlink.host';
  static const _port = 'lanlink.port';
  static const _token = 'lanlink.token';
  static const _fingerprint = 'lanlink.fingerprint';
  static const _username = 'lanlink.username';
  static const _skippedUpdate = 'lanlink.skippedUpdate';

  String? get host => _prefs.getString(_host);
  int get port => _prefs.getInt(_port) ?? 8743;
  String? get token => _prefs.getString(_token);
  String? get fingerprint => _prefs.getString(_fingerprint);
  String? get username => _prefs.getString(_username);
  int get skippedUpdate => _prefs.getInt(_skippedUpdate) ?? 0;

  Future<void> saveHost(String host, int port) async {
    await _prefs.setString(_host, host);
    await _prefs.setInt(_port, port);
  }

  Future<void> saveSession({
    required String token,
    required String fingerprint,
    required String username,
  }) async {
    await _prefs.setString(_token, token);
    await _prefs.setString(_fingerprint, fingerprint);
    await _prefs.setString(_username, username);
  }

  Future<void> saveFingerprint(String fingerprint) async {
    await _prefs.setString(_fingerprint, fingerprint);
  }

  Future<void> skipUpdate(int versionCode) async {
    await _prefs.setInt(_skippedUpdate, versionCode);
  }

  Future<void> clearSkippedUpdate() async {
    await _prefs.remove(_skippedUpdate);
  }

  Future<void> clearSession() async {
    await _prefs.remove(_token);
  }

  Future<void> clearAll() async {
    await _prefs.remove(_host);
    await _prefs.remove(_port);
    await _prefs.remove(_token);
    await _prefs.remove(_fingerprint);
    await _prefs.remove(_username);
  }
}
