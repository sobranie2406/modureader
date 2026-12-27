import 'dart:convert';
import 'package:modu_reader/service/document_reader_rotation.dart';
import 'package:modu_reader/models/pdf_reading_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local region positions supplement (never replace) the original CFI.
class PdfReadingStateStore {
  PdfReadingStateStore(this.prefs);
  final SharedPreferences prefs;
  static const key = 'pdfReadingStates';
  static const prefix = '$key.v2.';
  static final _pending = Expando<Map<String, _Batch>>();
  static Future<void> _writes = Future.value();

  Map<String, dynamic>? _decode(String bookKey) {
    try {
      final raw = prefs.getString('$prefix$bookKey');
      // Lazy migration keeps the original collection intact, including corrupt data.
      final value = raw != null
          ? jsonDecode(raw)
          : jsonDecode(prefs.getString(key) ?? '{}')[bookKey];
      if (value is Map<String, dynamic> && value['enabled'] is bool) {
        return value;
      }
    } on Object {
      return null;
    }
    return null;
  }

  bool hasSavedMode(String bookKey) => _decode(bookKey) != null;
  Map<String, dynamic> read(String bookKey) =>
      _decode(bookKey) ?? {'enabled': false};

  Future<void> setEnabled(String bookKey, bool enabled) =>
      _update(bookKey, {'enabled': enabled, 'position': null, 'cfi': null});

  Object? readPageBreaks(String bookKey) {
    final state = read(bookKey);
    // An explicit null selects automatic labels. No choice defaults to physical pages.
    return state.containsKey('pageBreaks') ? state['pageBreaks'] : const [];
  }

  Future<void> savePageBreaks(
          String bookKey, List<Map<String, dynamic>>? breaks) =>
      _update(bookKey, {'pageBreaks': breaks});

  PdfReadingView readView(String bookKey) => _view(read(bookKey));

  PdfReadingView _view(Map<String, dynamic> entry) {
    try {
      return PdfReadingView.fromJson(entry['view'],
          legacyScreenRotation: DocumentReaderRotation.supported);
    } catch (_) {
      return const PdfReadingView();
    }
  }

  Future<void> saveView(String bookKey, PdfReadingView view, {bool? enabled}) =>
      _update(bookKey, {
        'view': PdfReadingView.fromJson(view.toJson()).toJson(),
        if (enabled != null) 'enabled': enabled
      });

  Future<void> savePosition(String bookKey, String cfi, dynamic position,
      {bool? enabled}) {
    if (position != null) {
      if (position is! Map ||
          position['page'] is! int ||
          position['page'] < 0 ||
          position['panel'] is! int ||
          position['panel'] < 0 ||
          position['panel'] > 8 ||
          position['signature'] is! String ||
          (position['signature'] as String).length > 4096 ||
          cfi.isEmpty) {
        throw const FormatException('Invalid PDF region position');
      }
      final center = position['center'];
      final zoom = position['zoom'];
      if (zoom != null &&
          (zoom is! num || !zoom.isFinite || zoom < 1 || zoom > 15)) {
        throw const FormatException('Invalid PDF page zoom');
      }
      if (center != null &&
          (center is! Map ||
              !['x', 'y'].every((key) =>
                  center[key] is num &&
                  (center[key] as num).isFinite &&
                  center[key] >= 0 &&
                  center[key] <= 1))) {
        throw const FormatException('Invalid PDF viewport position');
      }
      position = {
        'page': position['page'],
        'panel': position['panel'],
        'signature': position['signature'],
        if (zoom != null) 'zoom': (zoom as num).clamp(1, 8),
        if (center != null) 'center': {'x': center['x'], 'y': center['y']},
      };
    }
    return _update(bookKey, {
      'cfi': cfi,
      'position': position,
      if (enabled != null) 'enabled': enabled
    });
  }

  Future<void> _update(String bookKey, Map<String, dynamic> patch) {
    if (bookKey.isEmpty) throw ArgumentError('Empty document identity');
    final pending = _pending[prefs] ??= {};
    final current = pending[bookKey];
    if (current != null) {
      current.patches.add(patch);
      return current.done;
    }
    final patches = [patch];
    final operation = _writes.then((_) async {
      pending.remove(bookKey);
      final name = '$prefix$bookKey';
      final previous = prefs.getString(name);
      final decoded = _decode(bookKey);
      if (previous != null &&
          decoded == null &&
          !await prefs.setString('${prefix}corrupt.$bookKey', previous)) {
        throw StateError('Cannot back up damaged PDF state');
      }
      final entry = decoded ?? <String, dynamic>{'enabled': false};
      final pages = entry['pageViews'];
      if (pages is Map) {
        pages.removeWhere((_, value) => _defaultView(value));
      }
      for (final change in patches) {
        entry.addAll(change);
        final position = change['position'];
        if (position is! Map ||
            position['zoom'] is! num ||
            position['signature'] == 'original-target') {
          continue;
        }
        if (position['signature'] != 'pdf-spread') {
          final views = entry['pageViews'] is Map
              ? entry['pageViews'] as Map
              : <String, dynamic>{};
          final id = '${position['page']}:${position['panel']}';
          if (_defaultView(position)) {
            views.remove(id);
          } else {
            views[id] = position;
          }
          if (views.isNotEmpty) entry['pageViews'] = views;
        }
        entry['view'] = {..._view(entry).toJson(), 'zoom': position['zoom']};
      }
      if (entry['pageViews'] is Map && (entry['pageViews'] as Map).isEmpty) {
        entry.remove('pageViews');
      }
      final encoded = jsonEncode(entry);
      if (previous == encoded) return;
      try {
        if (!await prefs.setString(name, encoded)) {
          throw StateError('PDF reading position save failed');
        }
      } catch (_) {
        try {
          if (previous == null) {
            await prefs.remove(name);
          } else {
            await prefs.setString(name, previous);
          }
        } catch (_) {}
        rethrow;
      }
    });
    pending[bookKey] = (patches: patches, done: operation);
    _writes = operation.catchError((_) {});
    return operation;
  }

  static bool _defaultView(dynamic value) {
    if (value is! Map || value['zoom'] != 1) return false;
    final center = value['center'];
    return center == null ||
        (center is Map && center['x'] == .5 && center['y'] == .5);
  }
}

typedef _Batch = ({List<Map<String, dynamic>> patches, Future<void> done});
