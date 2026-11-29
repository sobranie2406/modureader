import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:modu_reader/service/moonplus_webdav/moonplus_books_sync.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_layout.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_ledger.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_paths.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_webdav_client.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';

void main() {
  const connection = LibraryConnection(
      url: 'https://dav.jianguoyun.com/dav/', username: 'u', password: 'p');

  group('月读 WebDAV 路径', () {
    test('根目录下的 .Moon+ 保留原样，非法字符逐段编码', () {
      final client = MoonplusWebdavClient(connection);
      addTearDown(client.close);
      expect(
        client.uri('.Moon+/books.sync').toString(),
        'https://dav.jianguoyun.com/dav/.Moon+/books.sync',
      );
      expect(
        client.uri('.Moon+/Cache/测试 书.epub.po').toString(),
        'https://dav.jianguoyun.com/dav/.Moon+/Cache/'
        '%E6%B5%8B%E8%AF%95%20%E4%B9%A6.epub.po',
      );
    });

    test('前缀参与解析，fromRoot 时忽略前缀', () {
      final client = MoonplusWebdavClient(connection, prefix: '我的坚果云/月读');
      addTearDown(client.close);
      expect(
        client.uri('.Moon+/Cache/a.epub.po').path,
        '/dav/%E6%88%91%E7%9A%84%E5%9D%9A%E6%9E%9C%E4%BA%91/'
        '%E6%9C%88%E8%AF%BB/.Moon+/Cache/a.epub.po',
      );
      expect(
        client.uri('.Moon+/books.sync', fromRoot: true).path,
        '/dav/.Moon+/books.sync',
      );
    });

    test('文件名里的 # 与 % 不会被当成 URL 语义', () {
      final client = MoonplusWebdavClient(connection);
      addTearDown(client.close);
      expect(client.uri('.Moon+/Cache/a#1%2.epub.po').path,
          '/dav/.Moon+/Cache/a%231%252.epub.po');
    });

    test('空路径回到根目录', () {
      final client = MoonplusWebdavClient(connection);
      addTearDown(client.close);
      expect(client.uri('').toString(), 'https://dav.jianguoyun.com/dav/');
    });
  });

  group('WebDAV 错误说明', () {
    test('404 指向排查方向', () {
      const error = MoonplusWebdavException(
          action: '读取文件', path: '.Moon+/books.sync', status: 404);
      expect(error.isNotFound, isTrue);
      expect(error.zh, contains('.Moon+/books.sync'));
      expect(error.zh, contains('同一个文件夹'));
    });

    test('409 说明是父目录缺失', () {
      const error = MoonplusWebdavException(
          action: '写回文件', path: '.Moon+/Cache/a.po', status: 409);
      expect(error.zh, contains('409'));
      expect(error.zh, contains('上级目录'));
    });

    test('鉴权失败与未知状态码都能读', () {
      expect(
          const MoonplusWebdavException(action: '读取目录', status: 401).zh,
          contains('应用密码'));
      expect(const MoonplusWebdavException(action: '读取目录', status: 502).zh,
          contains('502'));
      expect(const MoonplusWebdavException(action: '读取目录').toString(),
          contains('网络'));
    });
  });

  group('布局结果', () {
    test('前缀为空时 .Moon+ 就在根目录', () {
      const layout =
          MoonplusLayout(prefix: '', found: true, lines: ['在 WebDAV 根目录找到 .Moon+']);
      expect(layout.moonDirectory, '.Moon+');
      expect(layout.summary, contains('根目录'));
    });

    test('子目录前缀会拼进 .Moon+ 路径', () {
      const layout = MoonplusLayout(prefix: '我的坚果云/月读', found: true, lines: []);
      expect(layout.moonDirectory, '我的坚果云/月读/.Moon+');
      expect(layout.summary, contains('我的坚果云/月读/.Moon+'));
    });

    test('没找到时 summary 明确说明', () {
      const layout = MoonplusLayout(prefix: '', found: false, lines: []);
      expect(layout.summary, contains('没有找到'));
    });
  });

  group('统计分区布局（对齐 Moon v0.8.1）', () {
    test('设备分区按书文件在 books/ 子目录下', () {
      // Moon v0.8.1: Stats/devices/<md5(device_id)>/books/<md5(filename)>.json
      expect(
        MoonplusPaths.statsDeviceBook('dev-A', 'a.epub'),
        '.Moon+/Stats/devices/${MoonplusPaths.digest('dev-A')}'
        '/books/${MoonplusPaths.digest('a.epub')}.json',
      );
      expect(
        MoonplusPaths.statsDeviceIndex('dev-A'),
        '.Moon+/Stats/devices/${MoonplusPaths.digest('dev-A')}/index.json',
      );
    });

    test('旧版共用分区保持原样', () {
      expect(
        MoonplusPaths.statsLegacyBook('a.epub'),
        '.Moon+/Stats/books/${MoonplusPaths.digest('a.epub')}.json',
      );
      expect(MoonplusPaths.legacyStatsIndex, '.Moon+/Stats/index.json');
      expect(MoonplusPaths.legacyStatsFile, '.Moon+/Stats/stats.json');
    });

    test('不同目录的同名书算不同的统计文件', () {
      expect(MoonplusPaths.statsDeviceBook('dev-A', 'x/同名.epub'),
          isNot(MoonplusPaths.statsDeviceBook('dev-A', 'y/同名.epub')));
    });
  });

  group('书目解码容错', () {
    test('UTF-8 BOM 与首尾空白不影响解析', () {
      final json = utf8.encode('  [{"filename":"a.epub","bookName":"A"}]  ');
      final bytes = Uint8List.fromList(<int>[0xef, 0xbb, 0xbf, ...json]);
      expect(MoonplusBooksSync.decodeBytes(bytes).single.filename, 'a.epub');
    });

    test('gzip 压缩的 JSON 也能读', () {
      final json = utf8.encode('[{"filename":"b.epub"}]');
      // 用 dart:io 的标准 gzip 编码，正好验证月读写出的 gzip 能被解出来。
      // （package:archive 的 GZipEncoder.encode 返回可空类型，不能用。）
      final bytes = Uint8List.fromList(io.gzip.encode(json));
      expect(MoonplusBooksSync.decodeBytes(bytes).single.filename, 'b.epub');
    });

    test('认不出来时异常里带字节前缀，便于定位真机样本', () {
      final bytes = Uint8List.fromList(utf8.encode('<html>404</html>'));
      expect(
        () => MoonplusBooksSync.decodeBytes(bytes),
        throwsA(isA<FormatException>().having(
            (e) => e.toString(), 'message', contains('3c 68 74'))),
      );
    });

    test('WebDAV 探测文件不会被当成一本书', () {
      expect(MoonplusPaths.isIgnoredSidecar('__probe.po'), isTrue);
      expect(MoonplusPaths.isIgnoredSidecar('books_sync_version'), isTrue);
      expect(MoonplusPaths.isIgnoredSidecar('测试.epub'), isFalse);
    });
  });

  group('同步台账', () {
    test('字段能往返，缺字段不会炸', () {
      const book = MoonplusLedgerBook(
        md5: 'abc',
        path: 'file/moonplus-1-abc.epub',
        po: '1700000200000*4@0#4826:45.7%',
        sig: 'epubcfi(/6/2!/4/2/2:3)|0.4570',
        mtime: 1700000200000,
      );
      final again = MoonplusLedgerBook.fromJson(book.toJson());
      expect(again.md5, 'abc');
      expect(again.path, 'file/moonplus-1-abc.epub');
      expect(again.po, '1700000200000*4@0#4826:45.7%');
      expect(again.sig, endsWith('|0.4570'));
      expect(again.mtime, 1700000200000);
      expect(MoonplusLedgerBook.fromJson(null).md5, '');
      expect(MoonplusLedgerBook.fromJson({'m': 1}).md5, '');
    });

    test('record 只覆盖传入的字段', () {
      final ledger = MoonplusLedger(url: 'https://dav.example/dav/');
      ledger.record('a.epub', md5: 'hash', path: 'file/a.epub', mtime: 5);
      ledger.record('a.epub', po: '1*2:3.0%');
      final book = ledger['a.epub']!;
      expect(book.md5, 'hash');
      expect(book.path, 'file/a.epub');
      expect(book.po, '1*2:3.0%');
      expect(book.mtime, 5);
      expect(ledger['missing.epub'], isNull);
    });
  });
}
