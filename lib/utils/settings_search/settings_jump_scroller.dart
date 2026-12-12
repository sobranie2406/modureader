import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

/// Only inspect the destination page. A search never calls a control's action.
class SettingsJumpScroller extends StatefulWidget {
  const SettingsJumpScroller(
      {super.key,
      required this.child,
      required this.tileKey,
      this.fallbackKey});

  final Widget child;
  final String tileKey;
  final String? fallbackKey;

  @override
  State<SettingsJumpScroller> createState() => _SettingsJumpScrollerState();
}

class _SettingsJumpScrollerState extends State<SettingsJumpScroller> {
  Rect? _highlight;
  Element? _anchor;
  Timer? _timer;
  bool _fallback = false;
  bool _waitingForList = false;
  double? _previousOffset;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_reveal);
  }

  void _reveal(Duration _) {
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    final key = ValueKey(_fallback ? widget.fallbackKey! : widget.tileKey);
    Element? target;
    ScrollPosition? list;
    void visit(Element element) {
      if (target != null) return;
      final child = element.widget;
      if (child is Offstage && child.offstage) return;
      if (child.key == key) {
        target = element;
        return;
      }
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        if (axisDirectionToAxis(position.axisDirection) == Axis.vertical &&
            position.hasContentDimensions &&
            position.viewportDimension > 0) {
          list ??= position;
        }
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);

    final item = target;
    if (item != null) {
      // Zero-duration positioning also works with animations disabled.
      final box = item.findRenderObject();
      if (box == null) return;
      Scrollable.maybeOf(item, axis: Axis.vertical)
          ?.position
          .ensureVisible(box, alignment: 0.2);
      _anchor = item;
      WidgetsBinding.instance.addPostFrameCallback(_markTarget);
    } else {
      // Advance just the page's own lazy list. Hidden options reveal the
      // prerequisite instead, without enabling it or changing a preference.
      final position = list;
      if (position == null) {
        // Remote library settings load asynchronously before building a list.
        _waitingForList = true;
        return;
      }
      if (position.pixels != _previousOffset && position.extentAfter > 0.5) {
        _previousOffset = position.pixels;
        position.jumpTo((position.pixels + position.viewportDimension * .8)
            .clamp(position.minScrollExtent, position.maxScrollExtent));
      } else {
        position.jumpTo(position.minScrollExtent);
        if (_fallback || widget.fallbackKey == null) return;
        _previousOffset = null;
        _fallback = true;
      }
      WidgetsBinding.instance.addPostFrameCallback(_reveal);
    }
    WidgetsBinding.instance.scheduleFrame();
  }

  // The sliver header can resize the viewport after the initial scroll.
  void _markTarget(Duration _) {
    final item = _anchor;
    if (!mounted ||
        item == null ||
        !item.mounted ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final box = item.findRenderObject();
    final root = context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        root is! RenderBox) {
      return;
    }
    final rect = box.localToGlobal(Offset.zero, ancestor: root) & box.size;
    if (_highlight == rect) return;
    setState(() => _highlight = rect);
    _timer ??= Timer(const Duration(milliseconds: 1600), _clear);
    WidgetsBinding.instance.addPostFrameCallback(_markTarget);
  }

  void _clear() {
    _anchor = null;
    _timer?.cancel();
    if (_highlight != null) setState(() => _highlight = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            if (_waitingForList) {
              _waitingForList = false;
              WidgetsBinding.instance.addPostFrameCallback(_reveal);
              WidgetsBinding.instance.scheduleFrame();
            } else if (_anchor != null) {
              WidgetsBinding.instance.addPostFrameCallback(_markTarget);
              WidgetsBinding.instance.scheduleFrame();
            }
            return false;
          },
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (event) {
              if (_highlight != null) _clear();
              return false;
            },
            child: Stack(fit: StackFit.expand, children: [
              widget.child,
              if (_highlight != null) ...[
                Positioned.fromRect(
                  rect: _highlight!,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: const ValueKey('settings-search-highlight'),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                  ),
                ),
                if (_fallback)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: IgnorePointer(
                        child: Material(
                      color: Theme.of(context).colorScheme.inverseSurface,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                              ModuStrings.text(context, '该选项当前未显示，已定位到相关设置',
                                  'This option is hidden. Showing the related setting.'),
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onInverseSurface))),
                    )),
                  ),
              ],
            ]),
          ));
}
