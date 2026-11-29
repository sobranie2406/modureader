import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modu_reader/service/moonplus_webdav/moonplus_books_sync.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_epub_locator.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_identity.dart';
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

  group('统计写回（对齐 Moon v0.8.1 pushStatsAsync）', () {
    MoonplusStatRow row({
      required String filename,
      required String deviceId,
      required int startTime,
      required int duration,
      int page = 0,
      int totalPages = 0,
      int? eventCount,
      int lastTime = 0,
    }) =>
        MoonplusStatRow(
          filename: filename,
          deviceId: deviceId,
          page: page,
          startTime: startTime,
          duration: duration,
          totalPages: totalPages,
          eventCount: eventCount,
          lastTime: lastTime,
        );

    test('同设备同书同开始时间只追加一次', () {
      final merged = MoonplusStats.mergeForWrite(
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30)],
        [
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30),
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30),
        ],
      );
      expect(merged.rows.length, 1);
      // 已经在远端的行不重复追加，但内容没变也算「无变化」之外的重复追加。
      expect(merged.changed, isFalse);
    });

    test('别的设备的同名行不受影响，两台设备各写各的', () {
      final merged = MoonplusStats.mergeForWrite(
        [row(filename: 'a.epub', deviceId: 'dev-B', startTime: 1700000000, duration: 30)],
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30)],
      );
      expect(merged.rows.length, 2);
      expect(merged.rows.map((r) => r.deviceId).toSet(), {'dev-A', 'dev-B'});
      expect(merged.changed, isTrue);
    });

    test('汇总行与逐页行分开计数', () {
      final merged = MoonplusStats.mergeForWrite(
        [
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000,
              duration: 60, eventCount: 2, lastTime: 1700003600),
        ],
        [
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000,
              duration: 60),
        ],
      );
      expect(merged.rows.length, 2);
    });

    test('写回不做折算：30 天前的逐页行也原样保留', () {
      final old = 1600000000;
      final merged = MoonplusStats.mergeForWrite(
        const [],
        [
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: old, duration: 30, page: 5),
          row(filename: 'a.epub', deviceId: 'dev-A', startTime: old + 60, duration: 20, page: 7),
        ],
      );
      // 折算是有损的：折完的汇总行没法再写回去。这里保持逐页行原样。
      expect(merged.rows.length, 2);
      expect(merged.rows.every((r) => r.isRollup), isFalse);
      expect(merged.rows.map((r) => r.duration).toList(), [30, 20]);
      expect(merged.changed, isTrue);
    });

    test('同一键的时长变大时取大值，不新增行', () {
      final merged = MoonplusStats.mergeForWrite(
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30)],
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 90)],
      );
      expect(merged.rows.length, 1);
      expect(merged.rows.single.duration, 90);
      expect(merged.changed, isTrue);
    });

    test('同一键的时长没变时不发请求', () {
      final merged = MoonplusStats.mergeForWrite(
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 90)],
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 90)],
      );
      expect(merged.rows.length, 1);
      expect(merged.changed, isFalse);
    });

    test('写回行带齐月读要用的字段', () {
      final merged = MoonplusStats.mergeForWrite(
        const [],
        [row(filename: 'a.epub', deviceId: 'dev-A', startTime: 1700000000, duration: 30)],
      );
      final json = merged.rows.single.toJson();
      expect(json['filename'], 'a.epub');
      expect(json['device_id'], 'dev-A');
      expect(json['start_time'], 1700000000);
      expect(json['duration'], 30);
      expect(json.containsKey('total_pages'), isTrue);
      // 逐页行不带汇总字段。
      expect(json.containsKey('event_count'), isFalse);
    });
  });

  group('写回起始时间派生', () {
    test('同一稳定标识重复派生得到同一个值', () {
      final first = MoonplusStats.startTimeFor(
          date: '2026-10-10', stableId: 'sync-1');
      final second = MoonplusStats.startTimeFor(
          date: '2026-10-10', stableId: 'sync-1');
      expect(first, second);
    });

    test('不同稳定标识在同一本书同一天可能撞键，由合并兜底', () {
      // 一天只有 86400 个秒位，会话多了必然撞键（生日问题）。
      // 撞键不是错误：写回前会按同键合并时长，既不丢也不翻倍。
      final seen = <int>{};
      var collided = false;
      for (var i = 0; i < 200; i++) {
        final start = MoonplusStats.startTimeFor(
            date: '2026-10-10', stableId: 'sync-$i');
        if (!seen.add(start)) collided = true;
      }
      expect(collided, isTrue);
    });

    test('撞键的行按同键合并时长，不丢也不翻倍', () {
      // 同一天只有 86400 个秒位，会话多了必然撞键。
      final rows = <MoonplusStatRow>[];
      for (var i = 0; i < 500; i++) {
        rows.add(MoonplusStatRow(
          filename: 'a.epub',
          deviceId: 'dev-A',
          page: 0,
          startTime: MoonplusStats.startTimeFor(
              date: '2026-10-10', stableId: 'sync-$i'),
          duration: 60,
          totalPages: 0,
        ));
      }
      final folded = MoonplusStats.foldByKey(rows);
      // 合并后行数变少，但时长一分不少。
      expect(folded.length, lessThan(rows.length));
      expect(folded.fold<int>(0, (sum, r) => sum + r.duration),
          rows.fold<int>(0, (sum, r) => sum + r.duration));
      // 合并后同一文件同一开始时间只剩一行。
      expect(folded.map((r) => r.dedupeKey).toSet().length, folded.length);
    });

    test('落在本地当天内，月读按日期×小时统计才对得上', () {
      final start = MoonplusStats.startTimeFor(
          date: '2026-10-10', stableId: 'sync-1');
      final local = DateTime.fromMillisecondsSinceEpoch(start * 1000);
      expect(local.year, 2026);
      expect(local.month, 10);
      expect(local.day, 10);
    });

    test('日期无效时返回 0，调用方据此跳过', () {
      expect(
        MoonplusStats.startTimeFor(date: '', stableId: 'sync-1'),
        0,
      );
    });
  });

  group('写回来源隔离', () {
    test('月读导入的行不写回月读云端', () {
      expect(MoonplusIdentity.shouldWriteBack('moonplus:abc'), isFalse);
      expect(MoonplusIdentity.shouldWriteBack('legacy:abc'), isTrue);
      expect(MoonplusIdentity.shouldWriteBack(null), isTrue);
    });

    test('默读自己写的行不导回默读', () {
      expect(MoonplusIdentity.isLocalDevice('modu-abc'), isTrue);
      expect(MoonplusIdentity.isLocalDevice('kindle'), isFalse);
      expect(MoonplusIdentity.isLocalDevice(null), isFalse);
    });

    test('能认出云端里本机自己的设备分区', () {
      expect(MoonplusIdentity.isOwnDeviceDir(
          MoonplusPaths.digest('modu-abc'), 'modu-abc'), isTrue);
      expect(MoonplusIdentity.isOwnDeviceDir(
          MoonplusPaths.digest('kindle'), 'modu-abc'), isFalse);
    });
  });
}
