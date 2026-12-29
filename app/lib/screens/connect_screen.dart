import 'dart:async';

import 'package:flutter/material.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../app_controller.dart';
import '../discovery/lan_discovery.dart';
import '../theme.dart';
import '../widgets.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.controller,
    required this.onConnected,
  });

  final AppController controller;
  final VoidCallback onConnected;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _host = TextEditingController();
  final _discovery = LanDiscovery();
  StreamSubscription<List<DiscoveredHost>>? _sub;
  List<DiscoveredHost> _hosts = const [];
  String? _error;
  bool _busy = false;
  bool _autoTried = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.store.host;
    if (saved != null) {
      _host.text = '$saved:${widget.controller.store.port}';
    }
    _sub = _discovery.stream.listen((hosts) {
      if (!mounted) return;
      setState(() => _hosts = hosts);
      if (!_autoTried && !_busy && hosts.length == 1) {
        _autoTried = true;
        final host = hosts.first;
        _host.text = '${host.address}:${host.port}';
        unawaited(_connect(host.address, host.port));
      }
    });
    _autoTried = saved != null && saved.isNotEmpty;
    unawaited(_discovery.start());
    unawaited(_trySavedHost());
  }

  Future<void> _trySavedHost() async {
    final saved = widget.controller.store.host;
    if (saved == null || saved.isEmpty) {
      _autoTried = false;
      return;
    }
    try {
      final api = LanApi(
        host: saved,
        port: widget.controller.store.port,
        pinnedFingerprint: widget.controller.store.fingerprint,
        allowUnpinned: widget.controller.store.fingerprint == null,
      );
      await api.status();
      api.close();
      if (!mounted || _busy) {
        _autoTried = false;
        return;
      }
      await _connect(saved, widget.controller.store.port);
    } catch (_) {
      _autoTried = false;
      if (_hosts.length == 1 && mounted && !_busy) {
        _autoTried = true;
        final host = _hosts.first;
        _host.text = '${host.address}:${host.port}';
        await _connect(host.address, host.port);
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    unawaited(_discovery.dispose());
    _host.dispose();
    super.dispose();
  }

  Future<void> _connect(String host, int port) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = LanApi(
        host: host,
        port: port,
        pinnedFingerprint: widget.controller.store.fingerprint,
        allowUnpinned: true,
        token: widget.controller.store.token,
      );
      await widget.controller.attach(api);
      final status = await widget.controller.probe();
      final seen = api.seenFingerprint ?? status.fingerprint;
      if (!mounted) return;
      final trusted = await _confirmFingerprint(status, seen);
      if (!trusted) {
        setState(() => _busy = false);
        return;
      }
      api.pinnedFingerprint = seen;
      api.allowUnpinned = false;
      await widget.controller.store.saveHost(host, port);
      await widget.controller.store.saveFingerprint(seen);
      await widget.controller.restore();
      widget.onConnected();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmFingerprint(HostStatus status, String fingerprint) async {
    final saved = widget.controller.store.fingerprint;
    if (saved != null && saved.isNotEmpty && saved == fingerprint) {
      return true;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(status.hostname),
        content: Text(
          'User ${status.user}\nHome ${status.home}\n\nCertificate fingerprint:\n$fingerprint',
          style: const TextStyle(fontFamily: linkMono, fontSize: 12, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Trust'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connect')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Same WiFi. Pick a machine or type IP:8743.',
            style: TextStyle(color: linkSecondary, fontSize: 13),
          ),
          const SizedBox(height: 14),
          LinkPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('connect-host'),
                  controller: _host,
                  style: const TextStyle(fontFamily: linkMono, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Host',
                    hintText: '192.168.1.10:8743',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('connect-submit'),
                  onPressed: _busy
                      ? null
                      : () {
                          final parsed = parseHostPort(_host.text);
                          _connect(parsed.host, parsed.port);
                        },
                  child: Text(_busy ? 'Connecting…' : 'Connect'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: linkDanger, fontSize: 13)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Discovered',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          LinkPanel(
            padding: EdgeInsets.zero,
            child: _hosts.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No beacons yet.',
                      style: TextStyle(color: linkMuted, fontSize: 13),
                    ),
                  )
                : Column(
                    children: [
                      for (final host in _hosts)
                        LinkRow(
                          title: host.hostname,
                          subtitle: '${host.address}:${host.port}',
                          leading: const Icon(Icons.computer, size: 18, color: linkSecondary),
                          trailing: const Icon(Icons.chevron_right, size: 18, color: linkMuted),
                          onTap: _busy ? null : () => _connect(host.address, host.port),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
