import 'package:flutter/widgets.dart';
import 'package:modu_reader/utils/app_motion.dart';

const Key selectionChromeNormalKey =
    ValueKey<String>('selection-chrome-normal');
const Key selectionChromeSelectionKey =
    ValueKey<String>('selection-chrome-selection');

/// Swaps a toolbar between its regular and selection-mode contents.
///
/// The two layers are visible in mutually exclusive windows of one animation:
/// the outgoing layer fades out first, then a short empty window, then the
/// incoming layer fades in. It is therefore impossible for both rows of text
/// to be partially opaque at once (the old cross-fade looked like a double
/// exposure). Reversing the same controller gives the symmetric
/// "out first, in later" sequence when leaving selection mode.
///
/// The outgoing layer is a bare [Positioned] child, which gives it exactly the
/// same loosened constraints and alignment as the incoming sizing child. It
/// keeps the geometry it had before the mode change instead of being stretched
/// to the full row the moment the incoming layer becomes the stack's sizer.
class SelectionChromeSwitcher extends StatefulWidget {
  const SelectionChromeSwitcher({
    super.key,
    required this.selectionMode,
    required this.normal,
    required this.selection,
    this.duration = const Duration(milliseconds: 220),
    this.reverseDuration = const Duration(milliseconds: 160),
    this.normalCurve = bodyNormalCurve,
    this.selectionCurve = bodySelectionCurve,
    this.normalOffset = Offset.zero,
    this.selectionOffset = Offset.zero,
    this.alignment = Alignment.topCenter,
  });

  /// Outgoing content fades away over the first 38% of the transition.
  static const Curve headerNormalCurve =
      Interval(0.0, 0.38, curve: Curves.easeInCubic);

  /// Incoming content appears from 46%, leaving an 8% window where neither
  /// layer is visible. The two intervals never overlap, in either direction.
  static const Curve headerSelectionCurve =
      Interval(0.46, 1.0, curve: Curves.easeOutCubic);
  static const Curve bodyNormalCurve =
      Interval(0.0, 0.38, curve: Curves.easeInCubic);
  static const Curve bodySelectionCurve =
      Interval(0.46, 1.0, curve: Curves.easeOutCubic);

  final bool selectionMode;
  final Widget normal;
  final Widget selection;
  final Duration duration;
  final Duration reverseDuration;
  final Curve normalCurve;
  final Curve selectionCurve;

  /// Offset of the normal layer while it is the *incoming* layer.
  final Offset normalOffset;

  /// Offset of the selection layer while it is the *incoming* layer.
  final Offset selectionOffset;
  final AlignmentGeometry alignment;

  @override
  State<SelectionChromeSwitcher> createState() =>
      _SelectionChromeSwitcherState();
}

class _SelectionChromeSwitcherState extends State<SelectionChromeSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _normalOpacity;
  late Animation<double> _selectionOpacity;
  late Animation<Offset> _normalSlide;
  late Animation<Offset> _selectionSlide;
  bool _reduceMotion = false;

  // Keep the outgoing content as it looked before the mode changed. Otherwise
  // an exit would rebuild the fading selection bar with a cleared count and
  // disabled actions, and an enter would rebuild the regular bar underneath.
  Widget? _outgoingNormal;
  Widget? _outgoingSelection;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: widget.reverseDuration,
      value: widget.selectionMode ? 1 : 0,
    );
    _rebuildAnimations();
    _controller.addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed &&
        status != AnimationStatus.dismissed) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _outgoingNormal = null;
      _outgoingSelection = null;
    });
  }

  void _rebuildAnimations() {
    _normalOpacity = _controller
        .drive(CurveTween(curve: widget.normalCurve))
        .drive(Tween<double>(begin: 1.0, end: 0.0));
    _selectionOpacity =
        _controller.drive(CurveTween(curve: widget.selectionCurve));
    _normalSlide = _normalOpacity
        .drive(Tween<Offset>(begin: widget.normalOffset, end: Offset.zero));
    _selectionSlide = _selectionOpacity
        .drive(Tween<Offset>(begin: widget.selectionOffset, end: Offset.zero));
  }

  bool _prefersReducedMotion(BuildContext context) =>
      AppMotion.disabled ||
      AppMotion.platformDisabled ||
      (MediaQuery.maybeOf(context)?.disableAnimations ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = _prefersReducedMotion(context);
    if (reduceMotion == _reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (_controller.isAnimating) _controller.stop();
    _controller.value = widget.selectionMode ? 1 : 0;
  }

  @override
  void didUpdateWidget(covariant SelectionChromeSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.reverseDuration != oldWidget.reverseDuration) {
      _controller.reverseDuration = widget.reverseDuration;
    }
    if (widget.normalCurve != oldWidget.normalCurve ||
        widget.selectionCurve != oldWidget.selectionCurve ||
        widget.normalOffset != oldWidget.normalOffset ||
        widget.selectionOffset != oldWidget.selectionOffset) {
      _rebuildAnimations();
    }
    if (widget.selectionMode == oldWidget.selectionMode) return;
    if (widget.selectionMode) {
      _outgoingNormal = oldWidget.normal;
    } else {
      _outgoingSelection = oldWidget.selection;
    }
    if (_reduceMotion) {
      _outgoingNormal = null;
      _outgoingSelection = null;
      _controller.value = widget.selectionMode ? 1 : 0;
    } else if (widget.selectionMode) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  Widget _layer({
    required Widget child,
    required Animation<double> opacity,
    required Animation<Offset> slide,
    required bool interactive,
  }) {
    final content = FadeTransition(
      opacity: opacity,
      child: AnimatedBuilder(
        animation: slide,
        child: child,
        builder: (context, child) =>
            Transform.translate(offset: slide.value, child: child),
      ),
    );
    if (interactive) return content;
    return IgnorePointer(
      ignoring: true,
      child: ExcludeSemantics(
        excluding: true,
        child: ExcludeFocus(excluding: true, child: content),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_prefersReducedMotion(context)) {
      return widget.selectionMode ? widget.selection : widget.normal;
    }

    final resolvedAlignment =
        widget.alignment.resolve(Directionality.of(context));
    final showSelection = _controller.isForwardOrCompleted;
    final animating = _controller.isAnimating;
    final normalContent =
        showSelection ? (_outgoingNormal ?? widget.normal) : widget.normal;
    final selectionContent = showSelection
        ? widget.selection
        : (_outgoingSelection ?? widget.selection);

    // The outgoing layer stays exactly where it was; only the incoming layer
    // slides into place. A constant slide prevents the fading row from
    // drifting while it disappears.
    const zeroSlide = AlwaysStoppedAnimation<Offset>(Offset.zero);

    final selectedLayer = _layer(
      child: selectionContent,
      opacity: _selectionOpacity,
      slide: showSelection ? _selectionSlide : zeroSlide,
      interactive: showSelection,
    );
    final normalLayer = _layer(
      child: normalContent,
      opacity: _normalOpacity,
      slide: showSelection ? zeroSlide : _normalSlide,
      interactive: !showSelection,
    );

    final Widget? outgoing =
        animating ? (showSelection ? normalLayer : selectedLayer) : null;
    final Widget incoming = showSelection ? selectedLayer : normalLayer;
    final outgoingKey =
        showSelection ? selectionChromeNormalKey : selectionChromeSelectionKey;
    final incomingKey =
        showSelection ? selectionChromeSelectionKey : selectionChromeNormalKey;

    final List<Widget> layers = [];
    if (outgoing != null) {
      // A bare Positioned gives the outgoing layer the same loosened
      // constraints and alignment as the incoming sizing child, so its
      // geometry cannot change across the swap.
      layers.add(Positioned(key: outgoingKey, child: outgoing));
    }
    layers.add(KeyedSubtree(key: incomingKey, child: incoming));
    final Stack stack = Stack(
      alignment: resolvedAlignment,
      clipBehavior: Clip.none,
      children: layers,
    );

    return ClipRect(
      child: AnimatedSize(
        duration: widget.duration,
        reverseDuration: widget.reverseDuration,
        curve: Curves.easeInOutCubic,
        alignment: resolvedAlignment,
        child: stack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }
}
