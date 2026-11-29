import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'moonplus_progress.dart';

/// 月读「章号 + 章内字符偏移」↔ 默读 CFI 的转换器。
///
/// 两边的本质都是「spine 文档 + 元素路径 + 文本节点偏移」：
/// - 月读：`<章号>@<卷>#<章内字符数>`（字符数从 KOReader 目录项开始累计）
/// - 默读：`epubcfi(/6/<itemref>!/4/<元素步>:<文本偏移>)`
///
/// 章号来自 EPUB 的 NCX 目录；字符偏移按 XHTML 文本节点顺序累计。
/// 解析不出 EPUB 时返回 null，调用方退回「只同步百分比」。
class MoonplusEpubLocator {
 MoonplusEpubLocator._(this.spineHrefs, this.tocHrefs, this.documents);

 final List<String> spineHrefs;
 final List<String> tocHrefs;
 final List<Uint8List> documents;

 static MoonplusEpubLocator? parse(Uint8List bytes) {
   try {
     final archive = ZipDecoder().decodeBytes(bytes);
     final opfPath = _readText(archive, 'META-INF/container.xml')
         ?.replaceAll(RegExp(r'\s+'), ' ');
     final root = opfPath == null
         ? null
         : RegExp(r'full-path="([^"]+)"').firstMatch(opfPath)?.group(1);
     if (root == null) return null;
     final opfBytes = _readBytes(archive, root);
     if (opfBytes == null) return null;
     final opf = XmlDocument.parse(utf8.decode(opfBytes, allowMalformed: true));
     final opfDir = root.contains('/') ? root.substring(0, root.lastIndexOf('/')) : '';

     final manifest = <String, String>{};
     String? ncxHref;
     for (final item in opf.descendants.whereType<XmlElement>()) {
       if (item.name.local != 'item') continue;
       final id = item.getAttribute('id');
       final href = item.getAttribute('href');
       if (id == null || href == null) continue;
       manifest[id] = href;
       final media = item.getAttribute('media-type') ?? '';
       if (media == 'application/x-dtbncx+xml' || href.toLowerCase().endsWith('.ncx')) {
         ncxHref ??= href;
       }
     }
     final spine = <String>[];
     for (final ref in opf.descendants.whereType<XmlElement>()) {
       if (ref.name.local != 'itemref') continue;
       final href = manifest[ref.getAttribute('idref')];
       if (href != null) spine.add(_resolve(opfDir, href));
     }
     if (spine.isEmpty) return null;

     final toc = <String>[];
     if (ncxHref != null) {
       final ncxPath = _resolve(opfDir, ncxHref);
       final ncxBytes = _readBytes(archive, ncxPath);
       if (ncxBytes != null) {
         final ncx = XmlDocument.parse(utf8.decode(ncxBytes, allowMalformed: true));
         final ncxDir = ncxPath.contains('/')
             ? ncxPath.substring(0, ncxPath.lastIndexOf('/'))
             : '';
         for (final content in ncx.descendants.whereType<XmlElement>()) {
           if (content.name.local != 'content') continue;
           final src = content.getAttribute('src');
           if (src != null) toc.add(_resolve(ncxDir, src.split('#').first));
         }
       }
     }

     final documents = <Uint8List>[];
     for (final href in spine) {
       final bytes = _readBytes(archive, href) ??
           _readBytesBySuffix(archive, href.split('/').last);
       if (bytes == null) return null;
       documents.add(bytes);
     }
     return MoonplusEpubLocator._(spine, toc, documents);
   } on Object {
     return null;
   }
 }

 /// 月读进度 → 默读 CFI。
 String? moonToCfi(int chapterIndex, int offset) {
   if (chapterIndex < 1) return null;
   final spineIndex = _spineIndexForChapter(chapterIndex);
   if (spineIndex < 1 || spineIndex > documents.length) return null;
   final targets = _textTargets(documents[spineIndex - 1]);
   if (targets.isEmpty) return null;
   var wanted = offset < 0 ? 0 : offset;
   if (wanted > targets.last.start + targets.last.length) {
     wanted = targets.last.start + targets.last.length;
   }
   final target = targets.firstWhere(
       (item) => wanted < item.start + item.length,
       orElse: () => targets.last);
   final textOffset = wanted - target.start;
   final steps = target.path.map((index) => '/${2 * index}').join();
   return 'epubcfi(/6/${2 * spineIndex}!/4$steps:$textOffset)';
 }

 /// 默读 CFI → 月读进度（章号 + 章内字符偏移）。
 MoonplusProgress? cfiToMoon(String cfi, {double fraction = 0}) {
   final match = RegExp(r'^epubcfi\((.*)\)$').firstMatch(cfi.trim());
   if (match == null) return null;
   final inner = match.group(1)!;
   final bang = inner.indexOf('!');
   if (bang < 0) return null;
   final head = inner.substring(0, bang).split('/').where((s) => s.isNotEmpty).toList();
   if (head.length < 2) return null;
   final spineIndex = (int.tryParse(head[1]) ?? 0) ~/ 2;
   if (spineIndex < 1 || spineIndex > documents.length) return null;

   var tail = inner.substring(bang + 1);
   var textOffset = 0;
   final offsetMatch = RegExp(r':(\d+)$').firstMatch(tail);
   if (offsetMatch != null) {
     textOffset = int.tryParse(offsetMatch.group(1)!) ?? 0;
     tail = tail.substring(0, offsetMatch.start);
   }
   final path = <int>[];
   for (final part in tail.split('/')) {
     final step = int.tryParse(part);
     if (step == null) continue;
     final index = step ~/ 2;
     if (index == 2 && path.isEmpty) continue; // /4 是 body
     path.add(index);
   }
  final targets = _textTargets(documents[spineIndex - 1]);
  // 对不上 DOM 路径就返回 null，让上层降级为「只同步百分比」；
  // 猜 targets.last 会把 Kindle 拉到完全无关的段落，比不定位更糟。
  _TextTarget? target;
  for (final item in targets) {
    if (_samePath(item.path, path)) {
      target = item;
      break;
    }
  }
  if (target == null) return null;
  final absolute = target.start + (textOffset > target.length ? target.length : textOffset);
   return MoonplusProgress(
     updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
     chapterIndex: _chapterIndexForSpine(spineIndex),
     offset: absolute,
     fraction: fraction.clamp(0, 1).toDouble(),
   );
 }

 int _spineIndexForChapter(int chapterIndex) {
   if (chapterIndex <= tocHrefs.length) {
     final href = tocHrefs[chapterIndex - 1];
     final at = spineHrefs.indexOf(href);
     if (at >= 0) return at + 1;
   }
   return chapterIndex <= spineHrefs.length ? chapterIndex : 0;
 }

 int _chapterIndexForSpine(int spineIndex) {
   if (spineIndex < 1 || spineIndex > spineHrefs.length) return spineIndex;
   final href = spineHrefs[spineIndex - 1];
   final at = tocHrefs.indexOf(href);
   return at >= 0 ? at + 1 : spineIndex;
 }

 static bool _samePath(List<int> a, List<int> b) {
   if (a.length != b.length) return false;
   for (var i = 0; i < a.length; i++) {
     if (a[i] != b[i]) return false;
   }
   return true;
 }

 static List<_TextTarget> _textTargets(Uint8List bytes) {
   final doc = XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
   XmlElement? body;
   for (final element in doc.descendants.whereType<XmlElement>()) {
     if (element.name.local == 'body') {
       body = element;
       break;
     }
   }
   if (body == null) return const [];
   final result = <_TextTarget>[];
   var cursor = 0;
   void walk(XmlElement element, List<int> path) {
     var elementIndex = 0;
     for (final node in element.children) {
       if (node is XmlText) {
         final text = node.value;
         if (text.trim().isEmpty) continue; // 缩进空白不是阅读位置。
         result.add(_TextTarget(List<int>.from(path), cursor, text.length));
         cursor += text.length;
       } else if (node is XmlElement) {
         elementIndex++;
         walk(node, [...path, elementIndex]);
       }
     }
   }

   walk(body, const []);
   return result;
 }

 static String _resolve(String base, String href) {
   final parts = <String>[];
   if (base.isNotEmpty) parts.addAll(base.split('/'));
   for (final segment in href.split('/')) {
     if (segment == '..') {
       if (parts.isNotEmpty) parts.removeLast();
     } else if (segment.isNotEmpty && segment != '.') {
       parts.add(segment);
     }
   }
   return parts.join('/');
 }

 static Uint8List? _readBytes(Archive archive, String name) {
   for (final file in archive.files) {
     if (file.name != name && file.name != Uri.decodeFull(name)) continue;
     final content = file.content;
     if (content is Uint8List) return content;
     if (content is List<int>) return Uint8List.fromList(content);
   }
   return null;
 }

 static Uint8List? _readBytesBySuffix(Archive archive, String suffix) {
   for (final file in archive.files) {
     if (file.name.toLowerCase().endsWith(suffix.toLowerCase())) {
       return _readBytes(archive, file.name);
     }
   }
   return null;
 }

 static String? _readText(Archive archive, String name) {
   final bytes = _readBytes(archive, name);
   return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
 }
}

class _TextTarget {
 const _TextTarget(this.path, this.start, this.length);

 final List<int> path;
 final int start;
 final int length;
}
