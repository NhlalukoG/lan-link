import 'package:flutter/material.dart';

import '../api/lan_api.dart';
import '../widgets.dart';
import 'files_screen.dart';
import 'terminal_screen.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({
    super.key,
    required this.api,
    this.onLogout,
    this.extraTab,
  });

  final LanApi api;
  final Future<void> Function()? onLogout;
  final Widget? extraTab;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  String _filesPath = '';
  VoidCallback? _filesUp;

  Future<void> _logout() async {
    await widget.onLogout?.call();
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      FilesScreen(
        api: widget.api,
        onLogout: widget.onLogout,
        onBackAtRoot: widget.onLogout == null ? null : _logout,
        onPathChanged: (path) {
          if (_filesPath != path) setState(() => _filesPath = path);
        },
        onBindUp: (up) => _filesUp = up,
      ),
      TerminalScreen(api: widget.api),
      if (widget.extraTab != null) widget.extraTab!,
    ];
    final items = <LinkNavItem>[
      const LinkNavItem(icon: Icons.folder_outlined, label: 'Files'),
      const LinkNavItem(icon: Icons.terminal, label: 'Terminal'),
      if (widget.extraTab != null)
        const LinkNavItem(icon: Icons.dns_outlined, label: 'Host'),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 860;
    return PopScope(
      canPop: widget.onLogout == null && _index == 0 && _filesPath.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_index != 0) {
          setState(() => _index = 0);
          return;
        }
        if (_filesPath.isNotEmpty) {
          _filesUp?.call();
          return;
        }
        await _logout();
      },
      child: Scaffold(
        body: wide
            ? Row(
                children: [
                  LinkNavRail(
                    items: items,
                    index: _index,
                    onSelect: (value) => setState(() => _index = value),
                  ),
                  Expanded(child: IndexedStack(index: _index, children: pages)),
                ],
              )
            : IndexedStack(index: _index, children: pages),
        bottomNavigationBar: wide
            ? null
            : LinkNavBar(
                items: items,
                index: _index,
                onSelect: (value) => setState(() => _index = value),
              ),
        floatingActionButton: widget.onLogout == null || _index == 0
            ? null
            : FloatingActionButton.small(
                tooltip: 'Log out',
                backgroundColor: const Color(0xFF161B26),
                foregroundColor: const Color(0xFFF1F5F9),
                onPressed: _logout,
                child: const Icon(Icons.logout),
              ),
      ),
    );
  }
}
