import 'dart:io';

import 'package:flutter/material.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../api/session_store.dart';
import '../theme.dart';
import '../update/app_update.dart';

class UpdateGate extends StatefulWidget {
  const UpdateGate({
    super.key,
    required this.api,
    required this.store,
    required this.child,
  });

  final LanApi api;
  final SessionStore store;
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  UpdateManifest? _available;
  bool _busy = false;
  double? _progress;
  String? _error;
  File? _cached;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      _check();
    }
  }

  AppUpdateChecker get _checker =>
      AppUpdateChecker(api: widget.api, store: widget.store);

  Future<void> _check() async {
    try {
      final manifest = await _checker.check();
      if (!mounted || manifest == null) return;
      final cached = await _checker.readyCache(manifest.versionCode);
      setState(() {
        _available = manifest;
        _cached = cached;
      });
    } catch (_) {
      // Fail open like Duty launch checks.
    }
  }

  Future<void> _install() async {
    final manifest = _available;
    if (manifest == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
    });
    try {
      final apk = await _checker.download(
        manifest,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _progress = total > 0 ? received / total : null;
          });
        },
      );
      _cached = apk;
      await _checker.install(apk);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    final manifest = _available;
    if (manifest != null) {
      await widget.store.skipUpdate(manifest.versionCode);
    }
    if (mounted) setState(() => _available = null);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_available != null)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xCC090A0F),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _busy ? 'Updating app' : 'Update available',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${_available!.versionName}  ·  build ${_available!.versionCode}',
                            style: const TextStyle(color: linkSecondary, fontSize: 13),
                          ),
                          if (_available!.releaseNotes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              _available!.releaseNotes,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                          if (_cached != null && !_busy) ...[
                            const SizedBox(height: 8),
                            const Text(
                              'Cached APK ready.',
                              style: TextStyle(color: linkOk, fontSize: 12),
                            ),
                          ],
                          if (_busy) ...[
                            const SizedBox(height: 14),
                            LinearProgressIndicator(
                              value: _progress,
                              minHeight: 6,
                              color: linkAccent,
                              backgroundColor: linkBorder,
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(_error!, style: const TextStyle(color: linkDanger)),
                          ],
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _busy ? null : _install,
                            child: Text(_cached != null ? 'Install' : 'Download and install'),
                          ),
                          TextButton(
                            onPressed: _busy ? null : _skip,
                            child: const Text('Not now'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
