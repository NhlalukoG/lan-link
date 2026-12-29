import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/lan_api.dart';
import 'api/session_store.dart';
import 'app_controller.dart';
import 'daemon/host_runtime.dart';
import 'daemon/lan_tray.dart';
import 'screens/connect_screen.dart';
import 'screens/host_screen.dart';
import 'screens/login_screen.dart';
import 'screens/offline_screen.dart';
import 'screens/shell_screen.dart';
import 'screens/update_gate.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LanLinkRoot());
}

class LanLinkRoot extends StatefulWidget {
  const LanLinkRoot({super.key});

  @override
  State<LanLinkRoot> createState() => _LanLinkRootState();
}

class _LanLinkRootState extends State<LanLinkRoot> {
  AppController? _controller;
  HostRuntime? _runtime;
  LanTray? _tray;
  bool _linuxReady = false;
  bool _androidConnected = false;
  bool _showHostWhenOff = false;

  bool get _isLinux => Platform.isLinux;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _runtime?.removeListener(_onRuntime);
    _tray?.dispose();
    _runtime?.dispose();
    super.dispose();
  }

  void _onRuntime() {
    if (!mounted) return;
    if (_runtime?.running == true && !_linuxReady) {
      _attachLocal();
    }
    setState(() {});
  }

  Future<void> _attachLocal() async {
    final controller = _controller;
    final runtime = _runtime;
    if (controller == null || runtime == null) return;
    try {
      if (!await runtime.supervisor.isListening()) {
        await runtime.setEnabled(true);
      }
      final api = LanApi(host: '127.0.0.1', port: 8743, allowUnpinned: true);
      await controller.attach(api);
      final status = await controller.probe();
      api.pinnedFingerprint = api.seenFingerprint ?? status.fingerprint;
      api.allowUnpinned = false;
      api.token = await runtime.supervisor.localToken();
      _linuxReady = true;
      _showHostWhenOff = false;
    } catch (e) {
      runtime.error = '$e';
      _linuxReady = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _boot() async {
    final prefs = await SharedPreferences.getInstance();
    final store = SessionStore(prefs);
    final controller = AppController(store: store);
    _controller = controller;
    if (_isLinux) {
      final runtime = HostRuntime();
      _runtime = runtime;
      runtime.addListener(_onRuntime);
      final tray = LanTray(runtime: runtime, onQuit: _quitLinux);
      _tray = tray;
      try {
        await tray.install();
      } catch (_) {
        // Tray is optional if the panel has no StatusNotifier host.
      }
      await runtime.startWatching();
      await _attachLocal();
    }
    if (mounted) setState(() {});
  }

  Future<void> _restartLinux() async {
    final runtime = _runtime;
    if (runtime == null) return;
    await runtime.refresh();
    if (!runtime.running) {
      _linuxReady = false;
      if (mounted) setState(() {});
      return;
    }
    await _attachLocal();
  }

  Future<void> _quitLinux() async {
    await _tray?.dispose();
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return MaterialApp(
      title: 'LanLink',
      debugShowCheckedModeBanner: false,
      theme: lanLinkTheme(),
      home: controller == null
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : AnimatedBuilder(
              animation: Listenable.merge([
                controller,
                ?_runtime,
              ]),
              builder: (context, _) => _home(controller),
            ),
    );
  }

  Widget _home(AppController controller) {
    if (_isLinux) {
      final runtime = _runtime;
      if (runtime == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (!runtime.running || !_linuxReady || controller.api == null) {
        if (_showHostWhenOff) {
          return HostScreen(
            api: controller.api ??
                LanApi(host: '127.0.0.1', port: 8743, allowUnpinned: true),
            supervisor: runtime.supervisor,
            runtime: runtime,
            onRestart: _restartLinux,
          );
        }
        return OfflineScreen(
          runtime: runtime,
          onOpenHost: () => setState(() => _showHostWhenOff = true),
        );
      }
      return ShellScreen(
        api: controller.api!,
        extraTab: HostScreen(
          api: controller.api!,
          supervisor: runtime.supervisor,
          runtime: runtime,
          onRestart: _restartLinux,
        ),
      );
    }

    if (!_androidConnected || controller.api == null) {
      return ConnectScreen(
        controller: controller,
        onConnected: () => setState(() => _androidConnected = true),
      );
    }
    final next = !controller.loggedIn
        ? LoginScreen(
            controller: controller,
            onBack: () => setState(() => _androidConnected = false),
          )
        : ShellScreen(
            api: controller.api!,
            onLogout: () async {
              await controller.logout();
              setState(() => _androidConnected = false);
            },
          );
    return UpdateGate(
      api: controller.api!,
      store: controller.store,
      child: next,
    );
  }
}
