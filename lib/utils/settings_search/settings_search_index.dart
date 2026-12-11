import 'package:flutter/foundation.dart';

part 'settings_search_entries.dart';

/// One searchable settings entry.
///
/// Settings labels live in code (L10n or [ModuStrings.text]), not in the
/// database, so the shelf search resolves them locally and instantly.
///
/// A hit is revealed, never changed:
///  * [tileKey] must match a `ValueKey` attached to the tile to reveal.
///  * [navPath] is the ordered list of tile keys to *tap* first in order to
///    drill into any sub-pages that host the tile (e.g. the "Provider Center"
///    navigation tile). Each tap follows the widget's real onPressed callback,
///    so no page-building logic is duplicated here.
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.id,
    required this.categoryId,
    required this.categoryLabelZh,
    required this.categoryLabelEn,
    required this.labelZh,
    required this.labelEn,
    this.keywords = const <String>[],
    this.tileKey,
    this.navPath = const <String>[],
  });

  final String id;
  final String categoryId;
  final String categoryLabelZh;
  final String categoryLabelEn;
  final String labelZh;
  final String labelEn;
  final List<String> keywords;
  final String? tileKey;
  final List<String> navPath;

  /// Continuous, case-insensitive substring match against every visible
  /// label plus aliases. Aliases carry simplified/traditional variants so
  /// searching "供应商", "供應商", "配置" or "provider" all find the same item.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return false;
    for (final text in <String>[
      labelZh,
      labelEn,
      categoryLabelZh,
      categoryLabelEn,
      ...keywords,
    ]) {
      if (text.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  String label(bool zh) => zh ? labelZh : labelEn;
  String categoryLabel(bool zh) => zh ? categoryLabelZh : categoryLabelEn;
}

/// Where a search hit should take the user.
class SettingsJumpTarget {
  const SettingsJumpTarget({
    required this.categoryId,
    this.tileKey,
    this.navPath = const <String>[],
  });

  final String categoryId;
  final String? tileKey;
  final List<String> navPath;
}

/// Hand-off between the search page and the home settings tab. The home shell
/// observes it to select the Settings destination; [SubMoreSettings] consumes
/// it to open the category and scroll to the exact tile.
final ValueNotifier<SettingsJumpTarget?> settingsJumpNotifier =
    ValueNotifier<SettingsJumpTarget?>(null);

/// All searchable settings entries (top-level categories, first-level tiles
/// and deep sub-page tiles). Kept in a generated file so the catalog can be
/// regenerated without touching matching/jump logic.
const List<SettingsSearchEntry> settingsSearchIndex =
    generatedSettingsSearchIndex;

/// All entries whose labels or aliases contain [query] as a continuous
/// substring. Empty query yields no results so the search page keeps its
/// "start typing" placeholder.
List<SettingsSearchEntry> searchSettings(String query) => settingsSearchIndex
    .where((entry) => entry.matches(query))
    .toList(growable: false);
