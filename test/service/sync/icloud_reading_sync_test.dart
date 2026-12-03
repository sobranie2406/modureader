import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/icloud_reading_sync.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'row_sync_test.dart' show fixture, bookRow, noteRow;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Database a, b;
  final cloud = <String, Map<String, Object?>>{};
  var writes = 0, conflicts = 0;
  setUp(() async {
    cloud.clear();
    writes = conflicts = 0;
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    a = await fixture();
    b = await fixture(bookId: 77);
    messenger.setMockMethodCallHandler(ICloudReadingSync.channel, (call) async {
      if (call.method == 'account') return 'account1';
      final args = call.arguments as Map;
      expect(args['account'], 'account1');
      if (call.method == 'read') {
        return {
          for (final id in args['ids'] as List)
            if (cloud.containsKey(id)) id: cloud[id]
        };
      }
      expect(call.method, 'write');
      if (conflicts > 0) {
        conflicts--;
        throw PlatformException(code: 'icloud_conflict');
      }
      expect(args['tag'], cloud[args['id']]?['tag']);
      cloud[args['id'] as String] = {
        'tag': 'v${++writes}',
        'payload': args['payload']
      };
      return null;
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(ICloudReadingSync.channel, null);
    await a.close();
    await b.close();
    PrivateLibrary.instance.setPluginActive(false);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<bool> sync(Database db, {SyncPreviewHook? preview}) =>
      ICloudReadingSync(RowSyncStore(db))
          .synchronize(enabled: () => true, preview: preview);

  test('same book on two devices exchanges history only and converges on retry',
      () async {
    await a.insert('tb_books', bookRow(2, md5: 'only-on-a'));
    await a.insert('tb_notes', noteRow(1, 'personal note'));
    await a.update('tb_books',
        {'last_read_position': 'chapter-3', 'reading_percentage': 0.7},
        where: 'id=1');
    await a.insert('tb_reading_time', {
      'book_id': 1,
      'date': '2026-12-01T12:00:00Z',
      'reading_time': 75,
      'round': 1
    });
    await a.insert('tb_reading_rounds', {
      'book_id': 1,
      'round_number': 1,
      'status': 'finished',
      'start_percentage': 0,
      'end_percentage': 1
    });
    conflicts = 1;
    expect(await sync(a), isTrue);
    expect(cloud, hasLength(2));
    for (final item in cloud.values) {
      final data = jsonDecode(utf8.decode(item['payload'] as Uint8List)) as Map;
      expect((data['records'] as List).map((r) => r['kind']),
          everyElement(isIn(['time', 'round', 'position'])));
    }
    final before = writes;
    expect(await sync(b), isTrue);
    expect(await b.query('tb_books'), hasLength(1));
    expect(
        (await b.query('tb_books')).single['last_read_position'], 'chapter-3');
    expect((await b.query('tb_reading_time')).single['book_id'], 77);
    expect((await b.query('tb_reading_rounds')).single['status'], 'finished');
    expect(await b.query('tb_notes'), isEmpty);
    expect(await sync(b), isTrue);
    expect(writes, before);
  });

  test('cancelled preview and private books do not write to iCloud', () async {
    await a.insert('tb_books', bookRow(2, md5: 'private'));
    final library = PrivateLibrary.instance;
    library.setPluginActive(true);
    await library.unlock();
    await library.setBooksPrivate([
      Book.mock().copyWith(id: 2, md5: 'private', filePath: 'file/private.epub')
    ], true);
    await expectLater(
        sync(a, preview: (view) async {
          expect(view.local.where((r) => r.id.contains('private')), isEmpty);
          return const SyncPreviewDecision.cancel();
        }),
        throwsA(isA<SyncPreviewCancelled>()));
    expect(writes, 0);
    expect(await sync(a), isTrue);
    expect(cloud, hasLength(1));
  });

  test(
      'source choice is device-local and preserves S3 and remote library configuration',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final prefs = Prefs();
    await prefs.prefs.setString('remoteLibraryConnection', 'independent');
    expect(prefs.iCloudReadingSync, isFalse);
    prefs.iCloudReadingSync = true;
    expect(prefs.iCloudReadingSync, isTrue);
    prefs.syncProtocol = 's3';
    expect(prefs.iCloudReadingSync, isFalse);
    prefs.syncProtocol = 'webdav';
    expect(prefs.iCloudReadingSync, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(prefs.iCloudReadingSync, isFalse);
    expect(prefs.prefs.getString('remoteLibraryConnection'), 'independent');
  });
}
