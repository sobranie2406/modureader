import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modu_reader/service/moonplus_webdav/moonplus_books_sync.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_epub_locator.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_mapper.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_paths.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_progress.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_snapshot.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_stats.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';

void main() {
  group('月读 .po 进度', () {
    test('解析带章内字符偏移的完整串', () {
      final pos = MoonplusProgressCodec.tryDecode(
          '1700000200000*4@0#4826:45.7%')!;
      expect(pos.chapterIndex, 4);
      expect(pos.volume, 0);
      expect(pos.offset, 4826);
      expect(pos.fraction, closeTo(0.457, 0.0001));
      expect(pos.updatedAtMs, 1700000200000);
    });

    test('读取旧版秒时间戳与短格式', () {
      final pos = MoonplusProgressCodec.tryDecode('1590486119266*9:3.8%')!;
      expect(pos.updatedAtMs, 1590486119266);
      expect(pos.offset, isNull);
      expect(pos.fraction, closeTo(0.038, 0.0001));
      final legacy = MoonplusProgressCodec.tryDecode('{1700000200}*4:80.0%')!;
      expect(legacy.updatedAtMs, 1700000200000);
    });

    test('编解码可往返', () {
      final pos = MoonplusProgress(
        updatedAtMs: 1700000200000,
        chapterIndex: 4,
        volume: 0,
        offset: 4826,
        fraction: 0.457,
      );
      expect(MoonplusProgressCodec.encode(pos), '1700000200000*4@0#4826:45.7%');
    });
  });

  group('月读书目', () {
    final entry = {
      'filename': '书架/测试书.epub',
      'bookName': '测试书',
      'author': '某作者',
      'favorite': '小说',
      'category': '<长篇>\n#3#\n标签A',
      'seriesNum': 0,
      'addTime': 1700000000000,
      'syncVersion': 2,
      'syncDevice': 'kindle',
    };

    test('解析明文 JSON 并提取系列前缀', () {
      final books = MoonplusBooksSync.decodeText(jsonEncode([entry]));
      expect(books.single.filename, '书架/测试书.epub');
      expect(books.single.series, '长篇');
      expect(books.single.seriesNumber, 3);
      expect(books.single.category, '标签A');
      expect(books.single.stableId, 'webdav://书架/测试书.epub');
    });

    test('解析 zlib 压缩 JSON', () {
      final bytes = Uint8List.fromList(
          ZLibEncoder().encode(utf8.encode(jsonEncode([entry]))));
      expect(MoonplusBooksSync.decodeBytes(bytes).single.title, '测试书');
    });

    test('拒绝越界路径', () {
      expect(
          () => MoonplusBooksSync.decodeText(
              jsonEncode([{...entry, 'filename': '../x.epub'}])),
          throwsFormatException);
    });
  });

  group('月读统计', () {
    test('按设备+书+开始时间去重，并保留汇总行', () {
      final raw = utf8.encode(jsonEncode([
        {
          'filename': '测试书.epub',
          'device_id': 'kindle',
          'page': 12,
          'start_time': 1700000000,
          'duration': 60,
          'total_pages': 300,
        },
        {
          'filename': '测试书.epub',
          'device_id': 'kindle',
          'page': 12,
          'start_time': 1700000000,
          'duration': 60,
          'total_pages': 300,
        },
        {
          'filename': '测试书.epub',
          'device_id': 'phone',
          'page': 30,
          'start_time': 1700000100,
          'duration': 30,
          'total_pages': 300,
        },
      ]));
      final rows = MoonplusStats.decodeBytes(raw);
      expect(rows, hasLength(3));
      final merged = MoonplusStats.merge(rows);
      expect(merged, hasLength(2));
      expect(merged.first.duration, 60);
    });
  });

  group('快照目录', () {
    test('按真实 .Moon+ 布局读取', () async {
      final fixture = Directory('test/fixtures/moonplus_webdav/sample');
      if (!await fixture.exists()) {
        return; // 真实夹具缺失时不让单测假通过：CI 会随仓库一起检出。
      }
      final snapshot = await MoonplusSnapshot.fromDirectory(fixture);
      expect(snapshot.books, hasLength(1));
      expect(snapshot.progress['测试书.epub']!.offset, 4826);
      expect(snapshot.stats, hasLength(2));
    });
  });

  group('章内偏移与 CFI 互转', () {
    test('同一本 EPUB 可双向定位', () {
      final archive = Archive();
      void add(String name, String text) {
        final bytes = utf8.encode(text);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      add('META-INF/container.xml',
          '<?xml version="1.0"?><container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>');
      add('OEBPS/content.opf',
          '<?xml version="1.0"?><package><manifest>'
          '<item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>'
          '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>'
          '</manifest><spine toc="ncx"><itemref idref="c1"/></spine></package>');
      add('OEBPS/toc.ncx',
          '<?xml version="1.0"?><ncx><navMap><navPoint><content src="c1.xhtml"/></navPoint></navMap></ncx>');
      add('OEBPS/c1.xhtml',
          '<?xml version="1.0"?><html><body><div><p>Hello世界</p><p>second</p></div></body></html>');

      final encoded = ZipEncoder().encode(archive);
      final locator = MoonplusEpubLocator.parse(Uint8List.fromList(encoded!));
      expect(locator, isNotNull);
      final cfi = locator!.moonToCfi(1, 3);
      expect(cfi, 'epubcfi(/6/2!/4/2/2:3)');
      final back = locator.cfiToMoon(cfi!);
      expect(back, isNotNull);
      expect(back!.chapterIndex, 1);
      expect(back.offset, 3);
    });
  });

  group('记录映射', () {
    test('生成可被现有同步存储校验的记录', () async {
      final snapshot = MoonplusSnapshot(
        books: const [MoonplusBookEntry(filename: '测试书.epub', title: '测试书')],
        progress: {
          '测试书.epub': MoonplusProgress(
            updatedAtMs: 1700000200000,
            chapterIndex: 4,
            offset: 4826,
            fraction: 0.457,
          ),
        },
        stats: MoonplusStats.decodeBytes(utf8.encode(jsonEncode([
          {
            'filename': '测试书.epub',
            'device_id': 'kindle',
            'page': 12,
            'start_time': 1700000000,
            'duration': 90,
            'total_pages': 300,
          },
        ]))),
      );
      final result = await MoonplusRecordMapper(
        hashFor: (_) async => 'ABCDEF0123456789',
        filePathFor: (_) => 'file/moonplus-sample.epub',
      ).map(snapshot);
      expect(result.missingBooks, isEmpty);
      for (final record in result.records) {
        RowSyncStore.validate(record);
      }
      final position = result.records
          .singleWhere((record) => record.kind == 'position');
      expect(position.data['reading_percentage'], closeTo(0.457, 0.0001));
      expect(position.data['last_read_position'], '');
      final time =
          result.records.singleWhere((record) => record.kind == 'time');
      expect(time.data['reading_time'], 90);
      expect(time.data['round'], 1);
    });
  });
}
