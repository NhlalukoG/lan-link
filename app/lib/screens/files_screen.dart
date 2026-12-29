import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../api/lan_api.dart';
import '../api/models.dart';
import '../files/downloads.dart';
import '../files/listing.dart';
import '../theme.dart';
import '../widgets.dart';
import 'editor_screen.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    required this.api,
    this.initialPath = '',
    this.onLogout,
    this.onBackAtRoot,
    this.onPathChanged,
    this.onBindUp,
  });

  final LanApi api;
  final String initialPath;
  final Future<void> Function()? onLogout;
  final Future<void> Function()? onBackAtRoot;
  final ValueChanged<String>? onPathChanged;
  final ValueChanged<VoidCallback>? onBindUp;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  late String _path;
  List<FileEntry> _entries = const [];
  bool _loading = false;
  bool _showHidden = true;
  bool _filterOpen = false;
  String _filter = '';
  FileSort _sort = FileSort.name;
  bool _ascending = true;
  String? _error;
  String? _downloadName;
  double? _downloadProgress;
  final _filterCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onBindUp?.call(_up);
      widget.onPathChanged?.call(_path);
    });
    _load();
  }

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  void _setPath(String path) {
    setState(() => _path = path);
    widget.onPathChanged?.call(path);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await widget.api.listFiles(_path);
      if (!mounted) return;
      setState(() => _entries = entries);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<FileEntry> get _visible {
    return visibleEntries(
      _entries,
      showHidden: _showHidden,
      filter: _filter,
      sort: _sort,
      ascending: _ascending,
    );
  }

  void _enter(FileEntry entry) {
    if (entry.denied) {
      showSnack(context, '${entry.name} is denied');
      return;
    }
    if (entry.isDirectory) {
      _setPath(entry.path);
      _load();
      return;
    }
    if (entry.editable) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EditorScreen(api: widget.api, path: entry.path),
        ),
      );
      return;
    }
    _download(entry);
  }

  void _up() {
    if (_path.isEmpty) return;
    final parts = _path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      _setPath('');
    } else {
      parts.removeLast();
      _setPath(parts.join('/'));
    }
    _load();
  }

  Future<void> _create(String kind) async {
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(kind == 'directory' ? 'New folder' : 'New file'),
        content: TextField(controller: nameCtrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true || name.isEmpty) return;
    try {
      await widget.api.createEntry(path: _path, name: name, kind: kind);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _rename(FileEntry entry) async {
    final nameCtrl = TextEditingController(text: entry.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(controller: nameCtrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true || name.isEmpty || name == entry.name) return;
    final dest = _path.isEmpty ? name : '$_path/$name';
    try {
      await widget.api.renameEntry(from: entry.path, to: dest);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _download(FileEntry entry) async {
    setState(() {
      _downloadName = entry.name;
      _downloadProgress = 0;
    });
    try {
      final tmpDir = await getTemporaryDirectory();
      final tmp = File('${tmpDir.path}/lanlink-${safeDownloadName(entry.name)}');
      final sink = tmp.openWrite();
      try {
        await widget.api.downloadToSink(
          entry.path,
          sink.add,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _downloadProgress = total > 0 ? received / total : null;
            });
          },
        );
        await sink.flush();
      } finally {
        await sink.close();
      }
      final saved = await publishToDownloads(name: entry.name, source: tmp);
      if (await tmp.exists()) await tmp.delete();
      if (mounted) showSnack(context, 'Saved $saved');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, '$e');
    } finally {
      if (mounted) {
        setState(() {
          _downloadName = null;
          _downloadProgress = null;
        });
      }
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    try {
      final bytes = await file.readAsBytes();
      await widget.api.upload(directory: _path, name: file.name, bytes: bytes);
      await _load();
      if (mounted) showSnack(context, 'Uploaded ${file.name}');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _openTrash() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _TrashScreen(api: widget.api)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _path.isEmpty ? '~' : _path,
          style: const TextStyle(fontFamily: linkMono, fontSize: 13),
        ),
        leading: _path.isEmpty
            ? (widget.onBackAtRoot == null
                ? null
                : IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => widget.onBackAtRoot?.call(),
                  ))
            : IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: _up,
              ),
        actions: [
          IconButton(
            tooltip: 'Filter this folder',
            onPressed: () => setState(() {
              _filterOpen = !_filterOpen;
              if (!_filterOpen) {
                _filter = '';
                _filterCtrl.clear();
              }
            }),
            icon: Icon(_filterOpen ? Icons.filter_alt : Icons.filter_alt_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onSelected: (value) {
              setState(() {
                if (value == 'asc') {
                  _ascending = true;
                } else if (value == 'desc') {
                  _ascending = false;
                } else {
                  _sort = FileSort.values.firstWhere((item) => item.name == value);
                }
              });
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'name',
                checked: _sort == FileSort.name,
                child: const Text('Name'),
              ),
              CheckedPopupMenuItem(
                value: 'size',
                checked: _sort == FileSort.size,
                child: const Text('Size'),
              ),
              CheckedPopupMenuItem(
                value: 'modified',
                checked: _sort == FileSort.modified,
                child: const Text('Modified'),
              ),
              CheckedPopupMenuItem(
                value: 'type',
                checked: _sort == FileSort.type,
                child: const Text('Type'),
              ),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(
                value: 'asc',
                checked: _ascending,
                child: const Text('Ascending'),
              ),
              CheckedPopupMenuItem(
                value: 'desc',
                checked: !_ascending,
                child: const Text('Descending'),
              ),
            ],
          ),
          IconButton(
            tooltip: _showHidden ? 'Hide dotfiles' : 'Show dotfiles',
            onPressed: () => setState(() => _showHidden = !_showHidden),
            icon: Icon(_showHidden ? Icons.visibility : Icons.visibility_off),
          ),
          IconButton(
            tooltip: 'Up',
            onPressed: _path.isEmpty ? null : _up,
            icon: const Icon(Icons.arrow_upward),
          ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'trash') {
                _openTrash();
              } else if (value == 'upload') {
                _upload();
              } else if (value == 'logout') {
                widget.onLogout?.call();
              } else {
                _create(value);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'file', child: Text('New file')),
              const PopupMenuItem(value: 'directory', child: Text('New folder')),
              const PopupMenuItem(value: 'upload', child: Text('Upload')),
              const PopupMenuItem(value: 'trash', child: Text('Trash')),
              if (widget.onLogout != null)
                const PopupMenuItem(value: 'logout', child: Text('Log out')),
            ],
          ),
        ],
      ),
      body: _loading && _entries.isEmpty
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
                if (_filterOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: TextField(
                      key: const Key('file-filter'),
                      controller: _filterCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Filter this folder',
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                      onChanged: (value) => setState(() => _filter = value),
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      key: const Key('file-list'),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final entry = visible[i];
                        return LinkRow(
                          title: entry.name,
                          subtitle: entry.denied
                              ? 'denied'
                              : entry.isDirectory
                                  ? 'folder'
                                  : formatBytes(entry.size),
                          muted: entry.denied,
                          leading: Icon(
                            entry.isDirectory
                                ? Icons.folder_outlined
                                : Icons.insert_drive_file_outlined,
                            size: 18,
                            color: entry.denied
                                ? linkMuted
                                : entry.isDirectory
                                    ? linkAccent
                                    : linkSecondary,
                          ),
                          onTap: () => _enter(entry),
                          trailing: entry.denied
                              ? const Icon(Icons.lock_outline, size: 16, color: linkMuted)
                              : PopupMenuButton<String>(
                                  onSelected: (value) async {
                                    if (value == 'rename') {
                                      await _rename(entry);
                                    } else if (value == 'download' &&
                                        !entry.isDirectory) {
                                      await _download(entry);
                                    } else if (value == 'trash') {
                                      final ok = await confirmAction(
                                        context,
                                        title: 'Trash ${entry.name}?',
                                        body: 'Move to LanLink trash.',
                                      );
                                      if (!ok) return;
                                      try {
                                        await widget.api.trashFile(entry.path);
                                        await _load();
                                      } on ApiException catch (e) {
                                        if (mounted) {
                                          setState(() => _error = e.message);
                                        }
                                      }
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'rename',
                                      child: Text('Rename'),
                                    ),
                                    if (!entry.isDirectory)
                                      const PopupMenuItem(
                                        value: 'download',
                                        child: Text('Download'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'trash',
                                      child: Text('Trash'),
                                    ),
                                  ],
                                ),
                        );
                      },
                    ),
                  ),
                ),
                if (_downloadName != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Downloading $_downloadName',
                          style: const TextStyle(fontSize: 12, color: linkSecondary),
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: _downloadProgress,
                          minHeight: 6,
                          color: linkAccent,
                          backgroundColor: linkBorder,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _TrashScreen extends StatefulWidget {
  const _TrashScreen({required this.api});

  final LanApi api;

  @override
  State<_TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<_TrashScreen> {
  List<Map<String, dynamic>> _entries = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.api.listTrash();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trash'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: const TextStyle(color: Color(0xFFF87171))),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _entries.length,
              itemBuilder: (context, i) {
                final entry = _entries[i];
                return LinkRow(
                  title: '${entry['name'] ?? ''}',
                  subtitle: '${entry['originalPath'] ?? ''}',
                  trailing: TextButton(
                    onPressed: () async {
                      try {
                        await widget.api.restoreTrash('${entry['id']}');
                        await _load();
                      } on ApiException catch (e) {
                        if (mounted) setState(() => _error = e.message);
                      }
                    },
                    child: const Text('Restore'),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
