import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:xterm/xterm.dart';

import '../api/lan_api.dart';
import '../theme.dart';

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.api});

  final LanApi api;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  late final Terminal _terminal;
  WebSocketChannel? _channel;
  String? _error;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    _terminal = Terminal(maxLines: 5000);
    _terminal.onOutput = (data) {
      _channel?.sink.add(data);
    };
    _terminal.onResize = (width, height, _, _) {
      _channel?.sink.add(
        jsonEncode({'type': 'resize', 'cols': width, 'rows': height}),
      );
    };
    _connect();
  }

  @override
  void dispose() {
    _channel?.sink.close();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final client = HttpClient()
        ..badCertificateCallback = (cert, host, port) {
          final seen = fingerprintOf(cert);
          final pinned = widget.api.pinnedFingerprint;
          if (pinned == null || pinned.isEmpty) return widget.api.allowUnpinned;
          return seen == pinned;
        };
      final channel = IOWebSocketChannel.connect(
        widget.api.wsUri(),
        customClient: client,
        headers: {
          if (widget.api.token != null)
            'Authorization': 'Bearer ${widget.api.token}',
        },
      );
      _channel = channel;
      channel.stream.listen(
        (event) {
          if (event is String) {
            if (event.startsWith('{')) {
              try {
                final json = jsonDecode(event);
                if (json is Map && json['type'] == 'status') {
                  _terminal.write('\r\n${json['message']}\r\n');
                  return;
                }
                if (json is Map && json['type'] == 'pong') return;
              } catch (_) {}
            }
            _terminal.write(event);
          } else if (event is List<int>) {
            _terminal.write(utf8.decode(event, allowMalformed: true));
          }
        },
        onError: (e) {
          if (mounted) setState(() => _error = '$e');
        },
        onDone: () {
          if (mounted) setState(() => _error = _error ?? 'Terminal disconnected');
        },
      );
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terminal'),
        actions: [
          IconButton(
            onPressed: _connecting
                ? null
                : () {
                    _channel?.sink.close();
                    _connect();
                  },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_error!, style: const TextStyle(color: Color(0xFFF87171))),
            ),
          Expanded(
            child: TerminalView(
              _terminal,
              autofocus: true,
              backgroundOpacity: 1,
              theme: TerminalTheme(
                cursor: linkAccent,
                selection: Color(0x6606B6D4),
                foreground: linkFg,
                background: linkBg,
                black: Color(0xFF090A0F),
                red: linkDanger,
                green: linkOk,
                yellow: Color(0xFFF59E0B),
                blue: Color(0xFF6366F1),
                magenta: Color(0xFFA78BFA),
                cyan: linkAccent,
                white: linkFg,
                brightBlack: linkMuted,
                brightRed: Color(0xFFFB7185),
                brightGreen: Color(0xFF34D399),
                brightYellow: Color(0xFFFBBF24),
                brightBlue: Color(0xFF818CF8),
                brightMagenta: Color(0xFFC4B5FD),
                brightCyan: Color(0xFF22D3EE),
                brightWhite: Color(0xFFFFFFFF),
                searchHitBackground: linkAccent,
                searchHitBackgroundCurrent: linkOk,
                searchHitForeground: linkInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
