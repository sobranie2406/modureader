import 'package:modu_reader/service/dictionary/local_dictionary.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

LocalDictionaryStore? _store;
LocalDictionaryStore defaultDictionaryStore() {
  final root = getBasePath('dictionaries');
  if (_store?.root != root) _store = LocalDictionaryStore(root);
  return _store!;
}

String dictionaryLabel(BuildContext context, String zh, String en) =>
    ModuStrings.text(context, zh, en);

// Keep every definition/example, but remove blank lines added by block tags.
String compactDictionaryText(String text) => text
    .replaceAll(RegExp(r'\r\n?'), '\n')
    .replaceAll(RegExp(r'\n[ \t]*(?:\n[ \t]*)+'), '\n')
    .trim();

String dictionaryError(BuildContext context, Object error) {
  final code = error is DictionaryFailure ? error.code : '';
  final (zh, en) = switch (code) {
    'name' => ('字典名称应为 1–80 个字符。', 'Use a name of 1–80 characters.'),
    'files' || 'companions' => (
        '每次导入一本字典：一个 MDX 及可选同名 MDD、图片、音频、CSS、JS；或同名字典的 IFO、IDX、DICT 及可选 SYN。也可使用单本字典 ZIP 保留资源目录。',
        'Import one MDX with optional matching MDD, images, audio, CSS and JS; or matching IFO, IDX, DICT and optional SYN. A ZIP can preserve resource directories.'
      ),
    'mdxSize' => ('MDX 正文文件不能超过 1 GiB。', 'MDX files are limited to 1 GiB.'),
    'mddSize' => (
        '单个 MDD 资源文件不能超过 4 GiB。',
        'Each MDD file is limited to 4 GiB.'
      ),
    'zipSize' => (
        'ZIP 不能超过 4 GiB，请解压后选择字典文件。',
        'ZIP files are limited to 4 GiB. Extract the dictionary and select its files.'
      ),
    'archiveSize' => (
        'ZIP 解压后单个文件不能超过 4 GiB，合计不能超过 8 GiB。',
        'Extracted files are limited to 4 GiB each and 8 GiB in total.'
      ),
    'fileCount' => (
        '一次最多导入 4096 个文件或 ZIP 项目。',
        'Import up to 4,096 files or ZIP entries at a time.'
      ),
    'wordCount' => (
        '每本字典最多支持 400 万条词条。',
        'A dictionary can contain up to 4 million entries.'
      ),
    'resourceCount' => (
        '每本字典最多支持 50 万项资源。可只导入 MDX 正文。',
        'A dictionary can contain up to 500,000 resources. You can import the MDX alone.'
      ),
    'totalSize' => (
        '解析后的正文、HTML 和资源合计不能超过 8 GiB。',
        'Decoded text, HTML and resources are limited to 8 GiB in total.'
      ),
    'resourceSize' => (
        '单个图片、音频等资源不能超过 64 MiB。',
        'Each resource is limited to 64 MiB.'
      ),
    'entrySize' => (
        '单条释义过长，请检查词条内容。',
        'A definition exceeds the entry size limit.'
      ),
    'indexSize' => (
        '单个字典索引不能超过 128 MiB。',
        'Each dictionary index is limited to 128 MiB.'
      ),
    'dataSize' => (
        'StarDict 解压后的正文不能超过 4 GiB。',
        'Uncompressed StarDict data is limited to 4 GiB.'
      ),
    'ifoSize' => (
        'StarDict 的 IFO 文件不能超过 2 MiB。',
        'StarDict IFO files are limited to 2 MiB.'
      ),
    'empty' => ('字典没有可查询的词条。', 'Dictionary has no entries.'),
    'archive' => (
        '压缩包路径、压缩方式或校验无效，未导入。',
        'Unsafe, unsupported or damaged archive; nothing was imported.'
      ),
    'io' => (
        '无法读取文件或写入字典，请检查文件权限和可用空间。',
        'Cannot read or save dictionary. Check file permissions and free space.'
      ),
    _ => (
        '字典不完整、损坏或格式暂不支持。请核对配套文件；暂不支持 MDX 3、LZO 压缩及加密正文。已有字典未改变。',
        'Dictionary is incomplete, damaged or unsupported. Check companion files. MDX 3, LZO and encrypted records are unsupported. Existing dictionaries are unchanged.'
      ),
  };
  return dictionaryLabel(context, zh, en);
}
