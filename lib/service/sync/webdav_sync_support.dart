part of 'webdav_client.dart';

// webdav_client encodes its relative path again. Digest must use the exact
// encoded request target, including the configured WebDAV directory.
class _RequestDigestParts extends DigestParts {
  _RequestDigestParts(DigestParts challenge, this.target) : super(null) {
    parts.addAll(challenge.parts);
  }

  final String target;
  @override
  String get uri => target;
}

extension _WebdavSyncSupport on WebdavClient {
  void _normalizeAuthenticationChallenges(Headers headers) {
    final values = headers['www-authenticate'];
    if (values == null) return;
    final scheme = RegExp(r'^\s*(Basic|Digest)\s+', caseSensitive: false);
    final challenges = <String>[];
    for (final value in values) {
      var start = 0;
      var quoted = false;
      var escaped = false;
      for (var i = 0; i < value.length; i++) {
        final character = value[i];
        if (escaped) {
          escaped = false;
        } else if (quoted && character == r'\') {
          escaped = true;
        } else if (character == '"') {
          quoted = !quoted;
        } else if (!quoted &&
            character == ',' &&
            scheme.hasMatch(value.substring(i + 1))) {
          challenges.add(value.substring(start, i).trim());
          start = i + 1;
        }
      }
      challenges.add(value.substring(start).trim());
    }
    if (challenges.length < 2) return;
    // The dependency expects one challenge. Keep its Digest-before-Basic order
    // without joining realms/parameters from different authentication schemes.
    final digest = challenges
        .where((value) =>
            scheme.firstMatch(value)?.group(1)?.toLowerCase() == 'digest')
        .firstOrNull;
    final basic = challenges
        .where((value) =>
            scheme.firstMatch(value)?.group(1)?.toLowerCase() == 'basic')
        .firstOrNull;
    headers.set('www-authenticate', digest ?? basic ?? challenges.first);
  }

  bool _isSyncDirectory(String path) {
    final clean = path.replaceFirst(RegExp(r'/$'), '');
    return path.endsWith('/') ||
        {
          SyncPaths.root,
          SyncPaths.books,
          SyncPaths.covers,
          SyncPaths.recordLog,
          'modu/reading-v1',
          'modu/progress-v1',
          'modu/weread-metadata-v1',
          'modu/bangumi-metadata-v1',
          'modu/document-reflow-v1',
        }.contains(clean) ||
        RegExp(r'^modu/(reading|progress)-v1/[0-9a-f]{32}(/[0-9a-f])?$')
            .hasMatch(clean) ||
        RegExp(r'^modu/record-log-v1/[0-9a-f]$').hasMatch(clean) ||
        RegExp(r'^modu/(weread-metadata-v1|bangumi-metadata-v1|document-reflow-v1)/[0-9a-f]{32}$')
            .hasMatch(clean);
  }

  // Do not enable Dio's automatic redirects: WebDAV needs to retain PROPFIND,
  // its XML body and Depth, and credentials must never cross origins. Only a
  // known directory's trailing slash may change; files and writes stay exact.
  Future<Response> _propfindWithDirectoryRedirect(String path,
      {required String body,
      required bool directory,
      bool depthOne = false}) async {
    final seen = <String>{};
    var target = path;
    var redirected = false;
    while (true) {
      late Response response;
      try {
        response = await _client.c.req(_client, 'PROPFIND', target, data: body,
            optionsHandler: (options) {
          options.followRedirects = false;
          options.validateStatus = (_) => true;
          options.headers!['depth'] = depthOne ? '1' : '0';
          options.headers!['content-type'] = 'application/xml;charset=UTF-8';
          options.headers!['accept'] = 'application/xml,text/xml';
          options.responseType = ResponseType.plain;
        });
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == null || status < 300 || status >= 400) rethrow;
        response = e.response!;
      }
      if (response.statusCode == 207) {
        if (redirected) {
          // A redirect to a resource-level 404 is not an empty cloud either.
          final xml = XmlDocument.parse(response.data as String);
          if (xml.findAllElements('response', namespace: 'DAV:').any((entry) =>
              RegExp(r'\s404(?:\s|$)').hasMatch(
                  entry.getElement('status', namespace: 'DAV:')?.innerText ??
                      ''))) {
            throw const FormatException('WebDAV 重定向后的目录不存在，已停止同步');
          }
        }
        return response;
      }
      if (redirected && response.statusCode == 404) {
        // readProps/safeReadDir interpret a genuine initial 404 as absence.
        // Never let a broken Location silently create an empty cloud library.
        throw const FormatException('WebDAV 重定向后的目录不存在，已停止同步');
      }
      final current = response.requestOptions.uri;
      seen.add(current.toString());
      final location = response.headers.value('location');
      Uri? next;
      try {
        if (location != null && location.trim().isNotEmpty) {
          next = current.resolve(location);
        }
      } catch (_) {/* malformed redirects remain a visible HTTP error */}
      String withoutSlash(Uri uri) => uri.path.replaceFirst(RegExp(r'/$'), '');
      if (!directory ||
          ![301, 302, 307, 308].contains(response.statusCode) ||
          next == null ||
          !['http', 'https'].contains(next.scheme) ||
          next.origin != current.origin ||
          next.userInfo.isNotEmpty ||
          next.hasFragment ||
          next.query != current.query ||
          next.path == current.path ||
          withoutSlash(next) != withoutSlash(current) ||
          seen.contains(next.toString()) ||
          seen.length >= 3) {
        throw DioException(
            requestOptions: response.requestOptions,
            response: response,
            type: DioExceptionType.badResponse);
      }
      AnxLog.info(
          'WebDAV directory redirect normalized: HTTP ${response.statusCode}, depth=${depthOne ? 1 : 0}');
      redirected = true;
      target = next.toString();
    }
  }

  Future<bool> _probeAtomicSyncWrites() async {
    final folder = '${SyncPaths.root}/.sync-probes/${const Uuid().v4()}';
    final target = '$folder/database8.db';
    final temp =
        await io.Directory.systemTemp.createTemp('modu-dav-capability-');
    final source = io.File('${temp.path}/probe');
    final received = io.File('${temp.path}/received');
    var created = false;
    try {
      await mkdirAll(folder);
      created = true;
      // Two writes can straddle a second boundary and falsely approve a
      // size+integer-mtime validator. Four distinct equal-size representations
      // within two seconds necessarily include writes in the same second.
      // A slow connection cannot provide that evidence: use the safe journal,
      // rather than waiting a second (which would hide the server defect).
      final elapsed = Stopwatch()..start();
      final validators = <String>[];
      for (final value in ['a', 'b', 'c', 'd']) {
        await source.writeAsString('modu-probe-$value');
        await uploadFileConditionally(source.path, target,
            expectedETag: validators.isEmpty ? null : validators.last,
            createOnly: validators.isEmpty);
        final props = await readProps(target);
        if (!WebdavClient.isStrongETag(props?.eTag) ||
            validators.contains(props!.eTag)) {
          return false;
        }
        validators.add(props.eTag!);
        await downloadFile(target, received.path);
        if (await received.readAsString() != 'modu-probe-$value') return false;
      }
      if (elapsed.elapsed >= const Duration(seconds: 2)) return false;
      await source.writeAsString('modu-probe-must-not-overwrite');
      for (final createOnly in [false, true]) {
        try {
          await uploadFileConditionally(source.path, target,
              expectedETag: validators.first, createOnly: createOnly);
          // A successful stale/duplicate write proves the validator unreliable.
          return false;
        } on DioException catch (e) {
          if (e.response?.statusCode != 412) rethrow;
        }
        await downloadFile(target, received.path);
        if (await received.readAsString() != 'modu-probe-d') return false;
      }
      return true;
    } on DioException catch (e) {
      // Even a matching token may be rejected by a broken implementation.
      // This isolated random object has no legitimate competing writers.
      final status = e.response?.statusCode;
      if ([405, 412, 501].contains(status)) return false;
      // A redirected probe GET cannot verify database writes. The journal
      // still reads back and verifies each real upload on the original server.
      if (e.requestOptions.method == 'GET' &&
          [301, 302, 303, 307, 308].contains(status)) {
        AnxLog.info(
            'WebDAV atomic probe read redirected (HTTP $status), using record log');
        return false;
      }
      // Authentication, transient network/server failures are not a capability.
      rethrow;
    } finally {
      if (created) {
        // Exact unique probe only; never delete the shared probe parent or data.
        try {
          await remove(target);
        } catch (_) {}
        try {
          await remove(folder);
        } catch (_) {}
      }
      await temp.delete(recursive: true);
    }
  }

  Future<List<RemoteFile>> _readCompleteSyncDirectory(String path) async {
    final endpoint = Uri.parse(_config['url'] as String);
    final directoryPath =
        path.replaceFirst(RegExp(r'^/+'), '').replaceFirst(RegExp(r'/+$'), '');
    final rootPath =
        '${endpoint.path.replaceFirst(RegExp(r'/+$'), '')}/${_safeEncodePath(directoryPath)}/';
    final root = endpoint.replace(
        path: Uri.decodeFull(rootPath), query: null, fragment: null);
    Uri next = root;
    final seen = <String>{};
    final entries = <String, RemoteFile>{};
    while (true) {
      if (next.origin != root.origin ||
          next.path != root.path ||
          next.userInfo.isNotEmpty ||
          next.fragment.isNotEmpty ||
          !seen.add(next.toString()) ||
          seen.length > 1000) {
        throw const FormatException('WebDAV 分页地址无效，已停止同步');
      }
      final response = await _propfindWithDirectoryRedirect(next.toString(),
          directory: true,
          depthOne: true,
          body: '<d:propfind xmlns:d="DAV:"><d:prop>'
              '<d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>');
      final xml = response.data as String;
      if (xml.length > 8 * 1024 * 1024) {
        throw const FormatException('WebDAV 目录响应过大');
      }
      final document = XmlDocument.parse(xml);
      final resources = document.findAllElements('response', namespace: 'DAV:');
      if (resources.isEmpty) throw const FormatException('WebDAV 返回了空的目录响应');
      for (final resource in resources) {
        final href = resource.getElement('href', namespace: 'DAV:')?.innerText;
        if (href == null) throw const FormatException('WebDAV 目录缺少路径');
        final uri = root.resolve(href);
        final decoded =
            Uri.decodeComponent(uri.path).replaceFirst(RegExp(r'/$'), '');
        final parent =
            Uri.decodeComponent(root.path).replaceFirst(RegExp(r'/$'), '');
        if (uri.origin != root.origin ||
            !decoded.startsWith('$parent/') && decoded != parent) {
          throw const FormatException('WebDAV 目录返回了越界路径');
        }
        if (decoded == parent) continue;
        final name = decoded.substring(parent.length + 1);
        if (name.isEmpty ||
            name.contains('/') ||
            name.contains('\\') ||
            name == '.' ||
            name == '..') {
          throw const FormatException('WebDAV 子路径无效');
        }
        final status =
            resource.getElement('status', namespace: 'DAV:')?.innerText;
        if (status != null && !RegExp(r'\s200(?:\s|$)').hasMatch(status)) {
          throw const FormatException('WebDAV 目录包含无法读取的条目');
        }
        final props = resource
            .findElements('propstat', namespace: 'DAV:')
            .where((p) => RegExp(r'\s200(?:\s|$)').hasMatch(
                p.getElement('status', namespace: 'DAV:')?.innerText ?? ''))
            .expand((p) => p.findElements('prop', namespace: 'DAV:'))
            .toList();
        if (props.isEmpty) throw const FormatException('WebDAV 子项属性读取失败');
        final directory = props.any((p) =>
            p.findAllElements('collection', namespace: 'DAV:').isNotEmpty);
        final sizes = props
            .expand(
                (p) => p.findElements('getcontentlength', namespace: 'DAV:'))
            .toList();
        entries[name] = RemoteFile(
            name: name,
            path: '$directoryPath/$name',
            isDir: directory,
            size: sizes.isEmpty ? null : int.tryParse(sizes.first.innerText));
        if (entries.length > 10000) throw const FormatException('同步目录超过安全限制');
      }
      final link = response.headers.value('link');
      if (link == null || link.trim().isEmpty) {
        // Nutstore documents a 750-item page limit. A full page without its
        // continuation token cannot safely be acknowledged as a complete scan.
        if ((root.host == 'dav.jianguoyun.com') && resources.length >= 750) {
          throw const FormatException('坚果云目录可能被截断，缺少分页信息，已停止同步');
        }
        break;
      }
      final match = RegExp(r'<([^>]+)>;\s*rel="next"').firstMatch(link);
      if (match == null) throw const FormatException('无法识别 WebDAV 分页信息');
      next = root.resolve(match[1]!);
    }
    return entries.values.toList();
  }
}
