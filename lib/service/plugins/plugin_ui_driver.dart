import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A plugin-visible snapshot of what is on screen.
///
/// Screenshots alone are not enough for an agent: pixel coordinates drift with
/// DPI, scroll position and platform, so a model without strong vision cannot
/// aim reliably. The semantics tree is the accessibility layer Flutter already
/// builds for screen readers — it carries stable node ids, labels and the
/// actions a control accepts, which is exactly what an agent needs to drive a
/// UI. A screenshot is then only confirmation, not the input.
class PluginUiNode {
  const PluginUiNode({
    required this.id,
    required this.rect,
    this.label = '',
    this.value = '',
    this.hint = '',
    this.tooltip = '',
    this.actions = const [],
    this.scrollIndex,
    this.scrollChildCount,
    this.children = const [],
  });

  final int id;
  final Rect rect;
  final String label;
  final String value;
  final String hint;
  final String tooltip;

  /// Action names this node accepts, already filtered to what may be driven.
  final List<String> actions;
  final int? scrollIndex;
  final int? scrollChildCount;
  final List<PluginUiNode> children;

  /// What an agent matches against, in one string.
  String get text => [label, value, hint, tooltip]
      .where((part) => part.isNotEmpty)
      .join(' · ');

  Map<String, Object?> toJson({int depth = 0}) => {
        'id': id,
        'rect': {
          'x': rect.left.round(),
          'y': rect.top.round(),
          'width': rect.width.round(),
          'height': rect.height.round(),
        },
        if (label.isNotEmpty) 'label': label,
        if (value.isNotEmpty) 'value': value,
        if (hint.isNotEmpty) 'hint': hint,
        if (tooltip.isNotEmpty) 'tooltip': tooltip,
        if (actions.isNotEmpty) 'actions': actions,
        if (scrollIndex != null) 'scrollIndex': scrollIndex,
        if (scrollChildCount != null) 'scrollChildCount': scrollChildCount,
        if (children.isNotEmpty && depth < PluginUiTree.maxDepth)
          'children': [
            for (final child in children) child.toJson(depth: depth + 1)
          ],
      };
}

/// Read-only access to the live semantics tree.
///
/// Bounded on purpose: the deep tree of a bookshelf is thousands of nodes, and
/// an agent cannot use more than a screenful at once.
class PluginUiTree {
  PluginUiTree();

  /// Held open while a snapshot is taken, then released by the caller.
  ///
  /// Not stored: [snapshot] only needs the tree that the open handle keeps
  /// alive, and holding the handle here would suggest this object owns it.

  static const int maxDepth = 6;
  static const int maxNodes = 400;

  /// The root of the on-screen tree, or null when nothing is laid out yet.
  static SemanticsNode? rootNode() {
    final binding = WidgetsBinding.instance;
    final views = binding.renderViews;
    for (final view in views) {
      final owner = view.owner;
      final semantics = owner?.semanticsOwner;
      final root = semantics?.rootSemanticsNode;
      if (root != null) return root;
    }
    return null;
  }

  /// Flattened nodes an agent can act on, each with its parent's rect context.
  List<PluginUiNode> snapshot() {
    final root = rootNode();
    if (root == null) return const [];
    var seen = 0;
    List<PluginUiNode> walk(SemanticsNode node) {
      if (++seen > maxNodes) return const [];
      final data = node.getSemanticsData();
      final children = <PluginUiNode>[];
      node.visitChildren((child) {
        children.addAll(walk(child));
        return seen <= maxNodes;
      });
      final node2 = PluginUiNode(
        id: node.id,
        rect: node.rect,
        label: data.label,
        value: data.value,
        hint: data.hint,
        tooltip: data.tooltip,
        actions: _actionNames(data.actions),
        scrollIndex: data.scrollIndex,
        scrollChildCount: data.scrollChildCount,
        children: children,
      );
      // Keep a node when it is actionable or has text; a bare container is
      // noise. Children are preserved either way through the parent.
      if (node2.text.isNotEmpty || node2.actions.isNotEmpty) {
        return [node2];
      }
      return children;
    }

    return walk(root);
  }

  /// `SemanticsData.actions` is a bit mask indexed by `SemanticsAction.index`.
  static List<String> _actionNames(int actions) {
    final names = <String>[];
    for (final action in _drivableActions) {
      if ((actions & action.index) != 0) names.add(action.name);
    }
    return names;
  }
}

/// Actions an agent may perform. Tapping, scrolling and text entry cover the
/// developer loop; anything that would dismiss a native sheet or open a
/// platform dialog is left to the user on purpose.
const List<SemanticsAction> _drivableActions = [
  SemanticsAction.tap,
  SemanticsAction.longPress,
  SemanticsAction.scrollLeft,
  SemanticsAction.scrollRight,
  SemanticsAction.scrollUp,
  SemanticsAction.scrollDown,
  SemanticsAction.increase,
  SemanticsAction.decrease,
  SemanticsAction.setText,
];

/// Drives the running application's UI through semantics.
///
/// This is the piece that makes actual UI testing possible for an agent: it
/// reaches real screens (settings, the plugin page, the reader) without a
/// human at the mouse, and without depending on a model's vision.
class PluginUiDriver {
  PluginUiDriver({this.awaitFrames = false});

  /// Whether to wait for a frame before reading or acting.
  ///
  /// Off by default on purpose: waiting means scheduling a frame and blocking
  /// on its callback, which only a live application advances. A widget test
  /// drives frames with `pump`, so a default-on wait would deadlock the suite.
  /// The developer host turns it on; tests leave it off.
  final bool awaitFrames;

  /// Takes a snapshot, holding semantics on only for the duration.
  Future<List<PluginUiNode>> read() async {
    final binding = WidgetsBinding.instance;
    final handle = binding.ensureSemantics();
    try {
      if (awaitFrames) await settle();
      return PluginUiTree().snapshot();
    } finally {
      handle.dispose();
    }
  }

  /// Waits for one frame and the rebuild it may have scheduled.
  ///
  /// Bounded: a frame that never arrives must not hang an agent call.
  Future<void> settle() {
    final binding = SchedulerBinding.instance;
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    binding.addPostFrameCallback((_) {
      binding.addPostFrameCallback((_) => finish());
      binding.scheduleFrame();
    });
    binding.scheduleFrame();
    return done.future.timeout(const Duration(seconds: 2), onTimeout: finish);
  }

  /// Performs [action] on the semantic node named by [nodeId].
  ///
  /// Refuses an action the node does not advertise, so an agent cannot invent
  /// gestures the control never accepted.
  Future<void> perform(int nodeId, String action, {String? text}) async {
    final binding = WidgetsBinding.instance;
    final handle = binding.ensureSemantics();
    try {
      if (awaitFrames) await settle();
      final root = PluginUiTree.rootNode();
      if (root == null) throw StateError('No UI is laid out yet.');
      final node = _find(root, nodeId);
      if (node == null) throw StateError('No on-screen node has id $nodeId.');
      final data = node.getSemanticsData();
      final name = action.trim();
      SemanticsAction? matched;
      for (final candidate in _drivableActions) {
        if (candidate.name == name) matched = candidate;
      }
      if (matched == null) {
        throw StateError('Action "$name" cannot be driven from here.');
      }
      if ((data.actions & matched.index) == 0) {
        throw StateError('Node $nodeId does not accept "$name".');
      }
      Object? args;
      if (matched == SemanticsAction.setText) {
        if (text == null) throw StateError('setText needs text.');
        args = text;
      }
      final owner = node.owner;
      if (owner == null) throw StateError('Node $nodeId is no longer live.');
      owner.performAction(nodeId, matched, args);
      if (awaitFrames) await settle();
    } finally {
      handle.dispose();
    }
  }

  static SemanticsNode? _find(SemanticsNode node, int id) {
    if (node.id == id) return node;
    SemanticsNode? found;
    node.visitChildren((child) {
      found = _find(child, id);
      return found == null;
    });
    return found;
  }
}

/// Raw pointer input, for the paths semantics cannot express.
///
/// A semantics tap is enough for most controls, but a drag, a pinch or a tap on
/// a canvas-backed reader has no node to act on. These events go through the
/// same gesture pipeline as a real finger.
class PluginPointerDriver {
  /// A tap at window coordinates.
  Future<void> tap(Offset position) async {
    // One pointer for the whole gesture. A fresh id on the up event made it an
    // orphan that no recogniser could pair with the down, so taps silently did
    // nothing.
    final pointer = _next();
    _emit(PointerDownEvent(position: position, pointer: pointer));
    _emit(PointerUpEvent(position: position, pointer: pointer));
  }

  /// A drag from [from] to [to], in [steps] samples.
  ///
  /// Events are dispatched in order without waiting between them: the gesture
  /// pipeline routes each one immediately, and inserting real delays made this
  /// unusable from a widget test, where only `pump` advances time.
  Future<void> drag(Offset from, Offset to, {int steps = 12}) async {
    final pointer = _next();
    _emit(PointerDownEvent(position: from, pointer: pointer));
    for (var step = 1; step <= steps; step++) {
      _emit(PointerMoveEvent(
          position: Offset.lerp(from, to, step / steps)!, pointer: pointer));
    }
    _emit(PointerUpEvent(position: to, pointer: pointer));
  }

  int _pointer = 0x40000;
  int _next() => _pointer++;

  void _emit(PointerEvent event) =>
      WidgetsBinding.instance.handlePointerEvent(event);
}

/// A screenshot of the running application, as PNG bytes.
///
/// Secondary evidence: an agent that can read the semantics tree rarely needs
/// it, but a visual regression in layout is invisible to semantics alone.
class PluginUiCapture {
  /// The boundary [ModuApp] wraps its whole surface in.
  ///
  /// The render root is not a repaint boundary by itself, so a screenshot has
  /// to be taken from one the app installs on purpose. Keeping the key here
  /// means the capture site and the app agree without importing each other.
  static final GlobalKey boundaryKey = GlobalKey(debugLabel: 'modu-ui-capture');

  /// Renders the app surface at [pixelRatio].
  ///
  /// [awaitFrames] matches [PluginUiDriver]: a live app waits for a clean
  /// paint, a widget test has already pumped one.
  Future<ui.Image> image(
      {double pixelRatio = 1, bool awaitFrames = false}) async {
    final context = boundaryKey.currentContext;
    final child = context?.findRenderObject();
    if (child is! RenderRepaintBoundary) {
      throw StateError('The app surface is not mounted yet.');
    }
    if (awaitFrames && child.debugNeedsPaint) {
      await PluginUiDriver(awaitFrames: true).settle();
    }
    if (child.debugNeedsPaint) {
      throw StateError('The app surface has not been painted yet.');
    }
    return child.toImage(pixelRatio: pixelRatio);
  }

  Future<List<int>> png(
      {double pixelRatio = 1, bool awaitFrames = false}) async {
    final captured =
        await image(pixelRatio: pixelRatio, awaitFrames: awaitFrames);
    try {
      final data = await captured.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('The frame could not be encoded.');
      return data.buffer.asUint8List();
    } finally {
      captured.dispose();
    }
  }
}
