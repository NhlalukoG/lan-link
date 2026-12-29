import 'package:flutter/material.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../daemon/daemon_supervisor.dart';
import '../daemon/host_runtime.dart';
import '../theme.dart';
import '../widgets.dart';

class HostScreen extends StatefulWidget {
  const HostScreen({
    super.key,
    required this.api,
    required this.supervisor,
    required this.onRestart,
    this.runtime,
  });

  final LanApi api;
  final DaemonSupervisor supervisor;
  final Future<void> Function() onRestart;
  final HostRuntime? runtime;

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> {
  HostStatus? _status;
  List<RemoteSession> _sessions = const [];
  String? _error;
  String _setupLog = '';
  String _daemonState = 'Checking…';
  bool _busy = false;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final running = await widget.supervisor.isListening();
      HostStatus? status;
      var sessions = <RemoteSession>[];
      if (running) {
        status = await widget.api.status();
        sessions = await widget.api.listSessions();
      }
      if (!mounted) return;
      setState(() {
        _running = running;
        _daemonState = running ? 'Running on port 8743' : 'Stopped';
        _status = status;
        _sessions = sessions;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _daemonState = 'Running, but the GUI could not talk to it';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await action();
      if (mounted) showSnack(context, message);
      await widget.onRestart();
      await _refresh();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
        showSnack(context, '$e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setup({required bool dryRun}) async {
    setState(() => _busy = true);
    try {
      final log = await widget.supervisor.runSetup(dryRun: dryRun);
      if (mounted) {
        setState(() => _setupLog = log);
        showSnack(context, dryRun ? 'Setup dry-run finished' : 'Setup finished');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(
        title: const Text('This machine'),
        actions: [
          IconButton(onPressed: _busy ? null : _refresh, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: linkDanger, fontSize: 13)),
            ),
          LinkPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status == null ? 'Daemon' : '${status.hostname}  ·  ${status.user}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _running ? linkOk : linkDanger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _daemonState,
                      style: TextStyle(
                        color: _running ? linkOk : linkDanger,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (status != null) ...[
                  Text(
                    status.home,
                    style: const TextStyle(
                      color: linkMuted,
                      fontFamily: linkMono,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status.fingerprint,
                    style: const TextStyle(
                      color: linkMuted,
                      fontFamily: linkMono,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...status.addresses.map(
                    (ip) => Text(
                      'https://$ip:${status.port}',
                      style: const TextStyle(fontFamily: linkMono, fontSize: 12),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                                () => widget.runtime?.setEnabled(true) ??
                                    widget.supervisor.start(),
                              ),
                      child: const Text('Turn on'),
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                                () => widget.runtime?.setEnabled(false) ??
                                    widget.supervisor.stop(),
                              ),
                      child: const Text('Turn off'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _setup(dryRun: true),
                      child: const Text('Setup dry-run'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _setup(dryRun: false),
                      child: const Text('Setup / allowlist'),
                    ),
                    FilledButton.tonal(
                      onPressed: _busy
                          ? null
                          : () => _run(() => widget.supervisor.publishApk()),
                      child: const Text('Publish APK update'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text('Sessions', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          LinkPanel(
            padding: EdgeInsets.zero,
            child: _sessions.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No active sessions',
                      style: TextStyle(color: linkMuted, fontSize: 13),
                    ),
                  )
                : Column(
                    children: [
                      for (final session in _sessions)
                        LinkRow(
                          title: '${session.user}  ·  ${session.clientIp}',
                          subtitle: session.local ? 'local GUI' : session.userAgent,
                          trailing: TextButton(
                            onPressed: () async {
                              await widget.api.revokeSession(session.id);
                              await _refresh();
                            },
                            child: const Text('Revoke'),
                          ),
                        ),
                    ],
                  ),
          ),
          if (_setupLog.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text('Setup output', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 8),
            LinkPanel(
              child: SelectableText(
                _setupLog,
                style: const TextStyle(fontFamily: linkMono, fontSize: 12, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
