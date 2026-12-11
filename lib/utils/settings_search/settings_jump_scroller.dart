import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';

/// Wraps a settings page and reveals a search hit without ever changing a
/// setting's value.
///
/// A hit may live on a deep sub-page (for example "Provider Center" under AI
/// settings). [navPath] is the ordered list of *navigation* tile keys to tap
/// through to reach that page; each tap goes through the tile's real
/// `InkWell.onTap`, so the app's own navigation code runs unchanged. Once the
/// path is walked, [tileKey] is scrolled into view and briefly highlighted.
///
/// Tiles live in lazy lists, and sub-pages are pushed as new routes, so every
/// lookup walks the **whole** live element tree (from the root) rather than
/// only this wrapper's subtree. Only navigation tiles are ever tapped — switch
/// tiles are explicitly excluded, because tapping one would mutate a setting.
class SettingsJumpScroller extends StatefulWidget {
  const SettingsJumpScroller({
    super.key,
    required this.child,
    this.tileKey,
    this.navPath = const <String>[],
  });

  final Widget child;
  final String? tileKey;

  /// Ordered navigation-tile keys to tap before revealing [tileKey].
  final List<String> navPath;

  @override
  State<SettingsJumpScroller> createState() => _SettingsJumpScrollerState();
}

class _SettingsJumpScrollerState extends State<SettingsJumpScroller> {
  static const int _maxAdvances = 24;

  int _navIndex = 0;
  int _advances = 0;
  bool _running = false;
  Timer? _highlightTimer;
  OverlayEntry? _highlightEntry;

  @override
  void initState() {
    super.initState();
    _maybeStart();
  }

  @override
  void didUpdateWidget(covariant SettingsJumpScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tileKey != oldWidget.tileKey ||
        !_sameList(widget.navPath, oldWidget.navPath)) {
      _navIndex = 0;
      _advances = 0;
      _running = false;
      _maybeStart();
    }
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _maybeStart() {
    if (_running) return;
    if (widget.tileKey == null && widget.navPath.isEmpty) return;
    _running = true;
    _run();
  }

  Future<void> _run() async {
    await _nextFrame();
    if (!mounted) return;

    // Phase 1: walk the navigation path, tapping each navigation tile.
    while (_navIndex < widget.navPath.length) {
      final key = widget.navPath[_navIndex];
      Element? tile = _findOnstageElement(ValueKey(key));
      var waited = 0;
      while (tile == null && waited < _maxAdvances && mounted) {
        if (!await _advanceScroll()) break;
        tile = _findOnstageElement(ValueKey(key));
        waited++;
      }
      if (tile == null || !mounted) break;
      await _reveal(tile);
      if (!_tapNavigationTile(tile)) break;
      _navIndex++;
      _advances = 0;
      // Let the pushed route mount before looking for the next key.
      await _delay(const Duration(milliseconds: 90));
      await _nextFrame();
    }

    // Phase 2: reveal the final tile.
    final tileKey = widget.tileKey;
    if (tileKey == null || !mounted) return;
    Element? target = _findOnstageElement(ValueKey(tileKey));
    var waited = 0;
    while (target == null && waited < _maxAdvances && mounted) {
      if (!await _advanceScroll()) break;
      target = _findOnstageElement(ValueKey(tileKey));
      waited++;
    }
    if (target == null || !mounted) return;
    await _reveal(target);
    _highlight(target);
  }

  /// Tap only navigation tiles. Switch tiles are deliberately excluded:
  /// tapping one would toggle a setting, which search navigation must never do.
  bool _tapNavigationTile(Element element) {
    final widget = element.widget;
    if (widget is SettingsTile &&
        widget.tileType == SettingsTileType.switchTile) {
      return false;
    }
    InkWell? ink;
    void visit(Element e) {
      if (ink != null) return;
      final w = e.widget;
      if (w is InkWell && w.onTap != null) {
        ink = w;
        return;
      }
      e.visitChildElements(visit);
    }

    visit(element);
    final onTap = ink?.onTap;
    if (onTap == null) return false;
    onTap();
    return true;
  }

  Future<void> _reveal(Element element) async {
    try {
      await Scrollable.ensureVisible(
        element,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        alignment: 0.1,
      );
    } catch (_) {
      // The tile may be in a route that is animating away; reveal is best-effort.
    }
  }

  /// Advance the largest scrollable in the tree by part of a viewport so lazy
  /// sections build. Returns false when no scrollable exists or we are spent.
  Future<bool> _advanceScroll() async {
    if (_advances >= _maxAdvances) return false;
    _advances++;
    final position = _findSettingsScrollPosition();
    if (position == null || !position.hasContentDimensions) {
      await _delay(const Duration(milliseconds: 60));
      return true;
    }
    final next = (position.pixels + position.viewportDimension * 0.7)
        .clamp(0.0, position.maxScrollExtent);
    if (next <= position.pixels) return false;
    try {
      await position.animateTo(
        next,
        duration: const Duration(milliseconds: 70),
        curve: Curves.linear,
      );
    } catch (_) {
      return false;
    }
    return true;
  }

  /// Finds the onstage element whose widget carries [key] anywhere in the
  /// live tree — including tiles inside pushed sub-page routes.
  Element? _findOnstageElement(Key key) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == key && _isOnstage(element)) {
        found = element;
        return;
      }
      element.visitChildElements(visit);
    }

    visit(root);
    return found;
  }

  bool _isOnstage(Element element) {
    if (element.renderObject == null || !element.renderObject!.attached) {
      return false;
    }
    var onstage = true;
    element.visitAncestorElements((ancestor) {
      final w = ancestor.widget;
      if (w is Offstage && w.offstage) {
        onstage = false;
        return false;
      }
      return true;
    });
    return onstage;
  }

  /// The settings list is the scrollable with the largest extent (a
  /// `NestedScrollView` may add several). Search from the root so sub-pages
  /// pushed on top of settings are reachable too.
  ScrollPosition? _findSettingsScrollPosition() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    ScrollPosition? best;
    double bestExtent = -1;
    void visit(Element element) {
      if (!_isOnstage(element)) return;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState && state.position.hasContentDimensions) {
          final extent = state.position.maxScrollExtent;
          if (extent > bestExtent) {
            bestExtent = extent;
            best = state.position;
          }
        }
      }
      element.visitChildElements(visit);
    }

    visit(root);
    return best;
  }

  /// A brief, non-interactive tint so the user can spot the revealed tile.
  void _highlight(Element element) {
    try {
      final box = element.renderObject as RenderBox;
      final topLeft = box.localToGlobal(Offset.zero);
      final overlay = Overlay.of(context, rootOverlay: true);
      final entry = OverlayEntry(
        builder: (_) => Positioned(
          left: topLeft.dx,
          top: topLeft.dy,
          width: box.size.width,
          height: box.size.height,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      );
      _highlightEntry?.remove();
      _highlightEntry = entry;
      overlay.insert(entry);
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
        try {
          entry.remove();
        } catch (_) {}
        if (identical(_highlightEntry, entry)) {
          _highlightEntry = null;
          _highlightTimer = null;
        }
      });
    } catch (_) {
      // Highlighting is cosmetic; never let it break the jump.
    }
  }

  Future<void> _nextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  Future<void> _delay(Duration duration) {
    final completer = Completer<void>();
    Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    try {
      _highlightEntry?.remove();
    } catch (_) {}
    _highlightEntry = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
