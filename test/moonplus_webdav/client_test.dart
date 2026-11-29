import 'package:flutter_test/flutter_test.dart';

import 'package:modu_reader/service/moonplus_webdav/moonplus_layout.dart';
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
}
