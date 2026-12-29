import 'package:flutter/material.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../theme.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.api, required this.path});

  final LanApi api;
  final String path;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final _text = TextEditingController();
  int _mtimeMs = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final file = await widget.api.readFile(widget.path);
      if (!mounted) return;
      setState(() {
        _text.text = file.content;
        _mtimeMs = file.mtimeMs;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    try {
      final file = await widget.api.writeFile(
        path: widget.path,
        content: _text.text,
        mtimeMs: _mtimeMs,
      );
      if (!mounted) return;
      setState(() {
        _mtimeMs = file.mtimeMs;
        _error = null;
      });
      showSnack(context, 'Saved');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.path,
          style: const TextStyle(fontFamily: linkMono, fontSize: 13),
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          IconButton(onPressed: _save, icon: const Icon(Icons.save_outlined)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFF87171)),
                    ),
                  ),
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLines: null,
                    expands: true,
                    style: const TextStyle(
                      fontFamily: linkMono,
                      fontSize: 13,
                      height: 1.45,
                    ),
                    decoration: const InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.all(16),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
