import 'package:flutter/material.dart';

import '../daemon/host_runtime.dart';
import '../theme.dart';

class OfflineScreen extends StatelessWidget {
  const OfflineScreen({
    super.key,
    required this.runtime,
    required this.onOpenHost,
  });

  final HostRuntime runtime;
  final VoidCallback onOpenHost;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LanLink')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'LanLink is off',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Use the top-bar icon, or turn it on here. The phone can reach this machine only while it is on. Files stay under ~.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: linkSecondary, height: 1.4),
                ),
                if (runtime.error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    runtime.error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: linkDanger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: runtime.busy
                      ? null
                      : () => runtime.setEnabled(true),
                  child: Text(runtime.busy ? 'Turning on…' : 'Turn on'),
                ),
                TextButton(
                  onPressed: onOpenHost,
                  child: const Text('This machine'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
