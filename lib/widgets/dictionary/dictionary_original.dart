import 'package:modu_reader/widgets/reading_page/reader_web_brightness.dart';
import 'package:modu_reader/widgets/webview/webview_hit_region.dart';
import 'dart:async';
import 'dart:convert';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/models/popup_output_style.dart';
import 'package:modu_reader/utils/webView/web_scrollbar.dart';

import 'package:modu_reader/page/home_page.dart' show webViewEnvironment;
import 'package:modu_reader/service/dictionary/dictionary_document.dart';
import 'package:modu_reader/service/dictionary/local_dictionary.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'dictionary_common.dart';

/// Inline original content, isolated from the reader and its application bridge.
class DictionaryOriginal extends StatefulWidget {
  const DictionaryOriginal(
      {super.key,
      required this.store,
      required this.entry,
      this.outputStyle = const TextStyle()});
  final TextStyle outputStyle;
  final LocalDictionaryStore store;
  final DictionaryEntry entry;
  @override
  State<DictionaryOriginal> createState() => _DictionaryOriginalState();
}

class _DictionaryOriginalState extends State<DictionaryOriginal> {
  DictionaryDocument? document;
  InAppWebViewController? controller;
  Timer? timer;
  bool failed = false, measuring = false;
  double height = 48;
  double fontSize = 14;
  String outputCss = '';
  late final _webBrightness = ReaderWebBrightness((script) async {
    await controller?.evaluateJavascript(source: script);
  });
  String foreground = '202124';
  // ponytail: cap native surface size; exceptionally long entries scroll inside.
  static const maxHeight = 8000.0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _updateText() {
    final style = widget.outputStyle;
    fontSize = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 14);
    final font = PopupOutputStyle.read().font;
    final url = document?.selectFont(font);
    final device = FontModel.deviceFamily(font);
    final family = url != null
        ? 'ModuPopupFont'
        : device == null
            ? null
            : jsonEncode(device);
    outputCss = [
      if (url != null)
        '@font-face{font-family:ModuPopupFont;src:url("$url");font-display:swap}',
      if (family != null)
        'body,body :is(p,span,div,li,dd,dt,td,font,blockquote){font-family:$family,sans-serif!important}',
      if (style.fontSize != null)
        'body{font-size:${fontSize}px!important}body :is(p,span,div,li,dd,dt,td,font,blockquote){font-size:inherit!important}',
    ].join();
  }

  @override
  void didUpdateWidget(DictionaryOriginal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.outputStyle != oldWidget.outputStyle) {
      _updateText();
      unawaited(_measure());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _webBrightness.bind(context);
    _updateText();
    foreground = (Theme.of(context).colorScheme.onSurface.toARGB32() & 0xffffff)
        .toRadixString(16)
        .padLeft(6, '0');
    timer?.cancel();
    // Read layout from the host, never expose a JS handler to dictionary scripts.
    if (TickerMode.valuesOf(context).enabled) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) => _measure());
    }
  }

  Future<void> _open() async {
    try {
      final result = await DictionaryDocument.open(widget.store, widget.entry);
      if (!mounted) {
        await result.close();
        return;
      }
      setState(() => document = result);
      _updateText();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> _measure() async {
    if (!mounted || failed || measuring || controller == null) return;
    measuring = true;
    try {
      final result = await controller!.evaluateJavascript(source: '''
        (() => {
          const b = document.body;
          if (!b) return 0;
          const css = ${jsonEncode(outputCss)};
          let style = document.head.querySelector('style[data-modu-popup]');
          if (!style && css) {
            style = document.createElement('style');
            style.setAttribute('data-modu-popup', '');
            document.head.append(style);
          }
          if (style && style.textContent !== css) style.textContent = css;
          b.style.fontSize = '${fontSize}px';
          b.style.color = '#$foreground';
          return Math.ceil(Math.max(b.getBoundingClientRect().height, b.scrollHeight));
        })()
      ''');
      if (!mounted || result is! num || !result.isFinite || result <= 0) return;
      final next = (result.toDouble() + 2).clamp(24.0, maxHeight);
      if ((next - height).abs() >= 1) setState(() => height = next);
    } catch (_) {
      // Navigation/disposal can race layout reads. Keep the last known height.
    } finally {
      measuring = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    _webBrightness.dispose();
    controller = null;
    document?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            dictionaryLabel(context, '原版加载失败，显示文字释义。',
                'Original unavailable; showing text.'),
            style: Theme.of(context).textTheme.bodySmall),
        SelectableText(compactDictionaryText(widget.entry.definition),
            style: widget.outputStyle.copyWith(
                fontSize: widget.outputStyle.fontSize ?? 14, height: 1.4)),
      ]);
    }
    if (document == null) {
      return Text(dictionaryLabel(context, '正在加载图文…', 'Loading content…'),
          style: Theme.of(context).textTheme.bodySmall);
    }
    final content = SizedBox(
      height: height,
      child: InAppWebView(
        webViewEnvironment: webViewEnvironment,
        initialUrlRequest: URLRequest(url: WebUri(document!.uri.toString())),
        gestureRecognizers: height >= maxHeight
            ? {
                Factory<VerticalDragGestureRecognizer>(
                    VerticalDragGestureRecognizer.new)
              }
            : const {},
        initialSettings: InAppWebViewSettings(
          useHybridComposition: false,
          javaScriptBridgeEnabled: false,
          javaScriptCanOpenWindowsAutomatically: false,
          supportMultipleWindows: true,
          useShouldOverrideUrlLoading: true,
          allowFileAccess: false,
          allowContentAccess: false,
          allowFileAccessFromFileURLs: false,
          allowUniversalAccessFromFileURLs: false,
          mediaPlaybackRequiresUserGesture: true,
          transparentBackground: true,
          verticalScrollBarEnabled: false,
        ),
        onWebViewCreated: (value) => controller = value,
        onRenderProcessGone: (_, __) {
          controller = null;
          timer?.cancel();
          if (mounted) setState(() => failed = true);
        },
        onLoadStop: (controller, _) async {
          if (!mounted) return;
          unawaited(installWebScrollbar(controller,
              reducedMotion: MediaQuery.disableAnimationsOf(context)));
          await _webBrightness.apply();
          await _measure();
        },
        onContentSizeChanged: (_, __, ___) => _measure(),
        shouldOverrideUrlLoading: (_, action) async =>
            document!.allows(action.request.url)
                ? NavigationActionPolicy.ALLOW
                : NavigationActionPolicy.CANCEL,
        onCreateWindow: (_, __) async => false,
        onPermissionRequest: (_, request) async => PermissionResponse(
            resources: request.resources,
            action: PermissionResponseAction.DENY),
        onReceivedError: (_, request, __) {
          if (request.isForMainFrame == true && mounted) {
            setState(() => failed = true);
          }
        },
      ),
    );
    return WebViewRouteGuard(child: content);
  }
}
