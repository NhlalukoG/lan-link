import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_link/api/models.dart';
import 'package:lan_link/files/downloads.dart';
import 'package:lan_link/files/listing.dart';
import 'package:lan_link/api/session_store.dart';
import 'package:lan_link/app_controller.dart';
import 'package:lan_link/screens/login_screen.dart';
import 'package:lan_link/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('formatBytes', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2 KB');
  });

  test('download names stay single files', () {
    expect(safeDownloadName('notes.txt'), 'notes.txt');
    expect(safeDownloadName('../secret'), '.._secret');
    expect(safeDownloadName('a/b'), 'a_b');
    expect(safeDownloadName('  '), 'download');
  });

  test('filter stays in the current listing', () {
    final entries = [
      FileEntry.fromJson({
        'name': 'Notes',
        'path': 'Notes',
        'kind': 'directory',
        'size': 0,
        'mtimeMs': 1,
        'editable': false,
        'denied': false,
        'hidden': false,
      }),
      FileEntry.fromJson({
        'name': 'todo.txt',
        'path': 'todo.txt',
        'kind': 'file',
        'size': 4,
        'mtimeMs': 2,
        'editable': true,
        'denied': false,
        'hidden': false,
      }),
    ];
    final visible = visibleEntries(
      entries,
      showHidden: true,
      filter: 'todo',
      sort: FileSort.name,
      ascending: true,
    );
    expect(visible.map((e) => e.name), ['todo.txt']);
  });

  test('file entry json', () {
    final entry = FileEntry.fromJson({
      'name': 'note.txt',
      'path': 'docs/note.txt',
      'kind': 'file',
      'size': 12,
      'mtimeMs': 1,
      'editable': true,
      'denied': false,
      'hidden': false,
    });
    expect(entry.name, 'note.txt');
    expect(entry.editable, isTrue);
  });

  testWidgets('login form renders username and password', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = AppController(store: SessionStore(prefs));
    await tester.pumpWidget(
      MaterialApp(
        theme: lanLinkTheme(),
        home: LoginScreen(controller: controller),
      ),
    );
    expect(find.byKey(const Key('login-username')), findsOneWidget);
    expect(find.byKey(const Key('login-password')), findsOneWidget);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
    expect(find.text('Sign in'), findsWidgets);
  });

  testWidgets('login form shows back when asked', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = AppController(store: SessionStore(prefs));
    var backed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: lanLinkTheme(),
        home: LoginScreen(
          controller: controller,
          onBack: () => backed = true,
        ),
      ),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(backed, isTrue);
  });

  testWidgets('file list renders entries', (tester) async {
    final entries = [
      FileEntry.fromJson({
        'name': 'docs',
        'path': 'docs',
        'kind': 'directory',
        'size': 0,
        'mtimeMs': 1,
        'editable': false,
        'denied': false,
        'hidden': false,
      }),
      FileEntry.fromJson({
        'name': 'note.txt',
        'path': 'note.txt',
        'kind': 'file',
        'size': 12,
        'mtimeMs': 1,
        'editable': true,
        'denied': false,
        'hidden': false,
      }),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            key: const Key('file-list'),
            children: [
              for (final entry in entries)
                ListTile(
                  title: Text(entry.name),
                  subtitle: Text(entry.isDirectory ? 'folder' : formatBytes(entry.size)),
                ),
            ],
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('file-list')), findsOneWidget);
    expect(find.text('docs'), findsOneWidget);
    expect(find.text('note.txt'), findsOneWidget);
  });
}
