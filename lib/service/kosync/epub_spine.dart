import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// 从 EPUB 里读出「某个 spine 文档的一串元素标签名」。
///
/// CFI 只记录元素序号，XPointer 需要标签名（div/p/span…），所以把 CFI 推给
/// KOReader 时，需要按 spine 序号打开对应章节，沿层级走一遍拿到名字。
/// 解析失败时返回 null，调用方退回「只同步百分比」。
class EpubSpine {
  EpubSpine._();

  /// [spineIndex] 从 1 开始；[steps] 是 `!` 之后的元素序号（已除以 2，
  /// 第 0 项是 body）。
  static List<String>? namesFor(
      Uint8List bytes, int spineIndex, List<int> steps) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final opfPath = _opfPath(archive);
      if (opfPath == null) return null;
      final opfBytes = _readBytes(archive, opfPath);
      if (opfBytes == null) return null;
      final opf = XmlDocument.parse(utf8.decode(opfBytes, allowMalformed: true));

      final manifest = <String, String>{};
      final spine = <String>[];
      for (final element in opf.descendants.whereType<XmlElement>()) {
        final name = element.name.local;
        if (name == 'item') {
          final id = element.getAttribute('id');
          final href = element.getAttribute('href');
          if (id != null && href != null) manifest[id] = href;
        } else if (name == 'itemref') {
          final idref = element.getAttribute('idref');
          if (idref != null) spine.add(idref);
        }
      }
      if (spineIndex < 1 || spineIndex > spine.length) return null;
      final href = manifest[spine[spineIndex - 1]];
      if (href == null) return null;

      final base = opfPath.contains('/')
          ? opfPath.substring(0, opfPath.lastIndexOf('/'))
          : '';
      var target = _resolve(base, href);
      var docBytes = _readBytes(archive, target);
      if (docBytes == null) {
        // 有些书的大小写/编码不规范，退化到按文件名后缀匹配。
        final wanted = href.split('/').last.toLowerCase();
        for (final file in archive.files) {
          if (file.name.toLowerCase().endsWith(wanted)) {
            docBytes = _readBytes(archive, file.name);
            if (docBytes != null) break;
          }
        }
      }
      if (docBytes == null) return null;

      final doc = XmlDocument.parse(utf8.decode(docBytes, allowMalformed: true));
      var node = doc.rootElement;
      final names = <String>[];
      for (var i = 0; i < steps.length; i++) {
        final children = node.children.whereType<XmlElement>().toList();
        final index = steps[i];
        if (index < 1 || index > children.length) return null;
        node = children[index - 1];
        if (i == 0) continue; // 第一层是 body，XPointer 里固定写 /body
        names.add(node.name.local.toLowerCase());
      }
      return names;
    } catch (_) {
      return null;
    }
  }

  static String? _opfPath(Archive archive) {
    final bytes = _readBytes(archive, 'META-INF/container.xml');
    if (bytes == null) return null;
    try {
      final doc = XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
      for (final element in doc.descendants.whereType<XmlElement>()) {
        if (element.name.local == 'rootfile') {
          return element.getAttribute('full-path');
        }
      }
    } catch (_) {}
    return null;
  }

  static Uint8List? _readBytes(Archive archive, String name) {
    for (final file in archive.files) {
      if (file.name != name && file.name != Uri.decodeFull(name)) continue;
      try {
        final data = file.readBytes();
        if (data != null) return Uint8List.fromList(data);
      } catch (_) {}
      final content = file.content;
      if (content is List<int>) return Uint8List.fromList(content);
    }
    return null;
  }

  static String _resolve(String base, String href) {
    final parts = <String>[];
    if (base.isNotEmpty) parts.addAll(base.split('/'));
    for (final segment in Uri.decodeFull(href).split('/')) {
      if (segment == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (segment != '.' && segment.isNotEmpty) {
        parts.add(segment);
      }
    }
    return parts.join('/');
  }
}
