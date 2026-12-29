import '../api/models.dart';

enum FileSort { name, size, modified, type }

List<FileEntry> visibleEntries(
  List<FileEntry> entries, {
  required bool showHidden,
  required String filter,
  required FileSort sort,
  required bool ascending,
}) {
  final query = filter.trim().toLowerCase();
  final visible = entries.where((entry) {
    if (!showHidden && entry.hidden) return false;
    if (query.isEmpty) return true;
    return entry.name.toLowerCase().contains(query);
  }).toList();

  int compare(FileEntry a, FileEntry b) {
    if (a.isDirectory != b.isDirectory) {
      return a.isDirectory ? -1 : 1;
    }
    final result = switch (sort) {
      FileSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      FileSort.size => a.size.compareTo(b.size),
      FileSort.modified => a.mtimeMs.compareTo(b.mtimeMs),
      FileSort.type => _ext(a.name).compareTo(_ext(b.name)),
    };
    if (result != 0) return ascending ? result : -result;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  visible.sort(compare);
  return visible;
}

String _ext(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}
