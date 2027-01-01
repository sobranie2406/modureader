import 'package:modu_reader/widgets/book_notes/book_notes_list.dart';
import 'package:modu_reader/models/reading_info.dart';
import 'package:modu_reader/widgets/settings/font_name_preview.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/service/book_player/reader_font_response.dart';
import 'package:modu_reader/service/app_brightness.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_appearance.dart';
import 'package:modu_reader/service/translate/official_api.dart';
import 'package:modu_reader/service/ocr/document_ocr_precache.dart';
import 'package:modu_reader/service/ocr/document_reflow_loader.dart';
import 'package:modu_reader/service/ocr/document_reflow_store.dart';
import 'package:modu_reader/service/ocr/local_ocr_service.dart';
import 'package:modu_reader/service/ocr/ocr_model_store.dart';
import 'package:modu_reader/service/ocr/ocr_models.dart';
import 'package:modu_reader/service/ocr/manga_page.dart';
import 'package:modu_reader/enums/lang_list.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/service/feedback/runtime_diagnostics.dart';
import 'package:modu_reader/service/book_player/document_type_store.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'dart:async';
import 'package:modu_reader/widgets/webview/recoverable_webview.dart';
import 'package:modu_reader/models/narration_position.dart';
import 'package:modu_reader/service/eink_refresh.dart';
import 'package:modu_reader/widgets/reading_page/reading_info_line.dart';
import 'package:modu_reader/widgets/reading_page/vertical_page_chrome.dart';
import 'package:modu_reader/service/translate/ai.dart';
import 'package:modu_reader/service/translate/classical_translation.dart';
import 'package:modu_reader/models/translation_text_style.dart';
import 'package:modu_reader/service/translate/reader_translation_modes.dart';
import 'package:modu_reader/service/translate/deepl.dart';
import 'package:modu_reader/service/translate/google_api.dart';
import 'package:modu_reader/service/translate/microsoft_free.dart';
import 'package:modu_reader/service/translate/reader_translation_session.dart';
import 'package:modu_reader/service/translate/full_text_translation_identity.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:ui';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/document_reading_mode.dart';
import 'package:modu_reader/service/book_player/document_reading_mode_store.dart';
import 'package:modu_reader/service/tts/tts_service.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/enums/reading_info.dart';
import 'package:modu_reader/enums/translation_mode.dart';
import 'package:modu_reader/enums/writing_mode.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_style.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/models/bookmark.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/models/reading_rules.dart';
import 'package:modu_reader/models/search_result_model.dart';
import 'package:modu_reader/models/toc_item.dart';
import 'package:modu_reader/models/pdf_page_numbering.dart';
import 'package:modu_reader/models/reader_progress.dart';
import 'package:modu_reader/page/book_player/image_viewer.dart';
import 'package:modu_reader/page/home_page.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/book_toc.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/providers/chapter_content_bridge.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/providers/sync_database_revision.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/service/book_player/reader_progress_session.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_http_client.dart';
import 'package:modu_reader/service/plugins/plugin_reader_mark_store.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/service/plugins/handlers/script_action_handler.dart';
import 'package:modu_reader/service/plugins/plugin_reader_open.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/book_player/document_layout_store.dart';
import 'package:modu_reader/service/book_player/pdf_reading_state_store.dart';
import 'package:modu_reader/models/pdf_reading_view.dart';
import 'package:modu_reader/models/document_page_layout.dart';
import 'package:modu_reader/service/book_player/reading_appearance.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/service/book_player/quick_mark_service.dart';
import 'package:modu_reader/service/book_player/reader_word_selection.dart';
import 'package:modu_reader/service/book_player/tts_text_result.dart';
import 'package:modu_reader/service/battery_level.dart';
import 'package:modu_reader/widgets/reading_page/reading_battery_indicator.dart';
import 'package:modu_reader/service/tts/tts_reader_wait.dart';
import 'package:modu_reader/providers/toc_search.dart';
import 'package:modu_reader/widgets/reading_page/search_navigation_bar.dart';
import 'package:modu_reader/widgets/reading_page/reader_loading_status.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/service/tts/base_tts.dart';
import 'package:modu_reader/service/tts/models/tts_sentence.dart';
import 'package:modu_reader/service/tts/tts_handler.dart';
import 'package:modu_reader/utils/coordinates_to_part.dart';
import 'package:modu_reader/utils/js/convert_dart_color_to_js.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/webView/gererate_url.dart';
import 'package:modu_reader/utils/webView/webview_console_message.dart';
import 'package:modu_reader/widgets/context_menu/context_menu.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:modu_reader/widgets/reading_page/style_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:url_launcher/url_launcher.dart';

import 'minute_clock.dart';

class EpubPlayer extends ConsumerStatefulWidget {
  final Book book;
  final String? cfi;
  final Function showOrHideAppBarAndBottomBar;
  final Function onLoadEnd;
  final List<ReadTheme> initialThemes;
  final Function updateParent;

  const EpubPlayer(
      {super.key,
      required this.showOrHideAppBarAndBottomBar,
      required this.book,
      this.cfi,
      required this.onLoadEnd,
      required this.initialThemes,
      required this.updateParent});

  @override
  ConsumerState<EpubPlayer> createState() => EpubPlayerState();
}

class EpubPlayerState extends ConsumerState<EpubPlayer> {
  Prefs get stylePrefs => Prefs.forReading(cssBookKey);
  String get cssBookKey => customCssBookKey(widget.book);
  late InAppWebViewController webViewController;
  late ContextMenu contextMenu;
  String cfi = '';
  double percentage = 0.0;
  String chapterTitle = '';
  String chapterHref = '';
  int chapterCurrentPage = 0;
  int chapterTotalPages = 0;
  int currentChapter = 0;
  int totalChapters = 0;
  final readingProgress = ValueNotifier<ReaderProgress>(const ReaderProgress());
  final _batteryLevel = ReadingBatteryLevel();
  int bookCurrentPage = 0;
  int bookTotalPages = 0;
  Map<String, double>? _lastVerticalInsets;
  bool _verticalInsetsPending = false;

  bool get _verticalPage =>
      stylePrefs.writingMode.isVertical ||
      (stylePrefs.writingMode == WritingModeEnum.auto &&
          writingMode.isVertical);

  bool get pagedVerticalText =>
      _verticalPage &&
      !supportsDocumentImages &&
      stylePrefs.pageTurnStyle != PageTurn.scroll;

  VerticalPageGeometry get _verticalGeometry {
    final info = stylePrefs.readingInfo;
    final textScaler = MediaQuery.textScalerOf(context);
    return VerticalPageGeometry(
        MediaQuery.viewPaddingOf(context),
        textScaler.scale(info.header.fontSize.clamp(8, 24)),
        textScaler.scale(info.footer.fontSize.clamp(8, 24)));
  }

  Map<String, double> get _selectionSafeInsets {
    final safe = MediaQuery.viewPaddingOf(context);
    return {
      'left': safe.left,
      'top': safe.top,
      'right': safe.right,
      'bottom': safe.bottom
    };
  }

  VerticalPageChrome get _verticalChrome => VerticalPageChrome(
        geometry: _verticalGeometry,
        chapterTitle: chapterTitle.isEmpty ? widget.book.title : chapterTitle,
        remainingPages:
            (chapterTotalPages - chapterCurrentPage).clamp(0, 100000000),
        currentPage: bookCurrentPage + 1,
        totalPages: bookTotalPages,
        color:
            Color(int.parse('0x${textColor ?? stylePrefs.readTheme.textColor}'))
                .withAlpha(180),
        redFrame: stylePrefs.verticalRedFrame,
        headerFont: _infoFont(stylePrefs.readingInfo.header.font),
        footerFont: _infoFont(stylePrefs.readingInfo.footer.font),
        headerColor: stylePrefs.readingInfo.header.textColor(
            Color(
                int.parse('0x${textColor ?? stylePrefs.readTheme.textColor}')),
            defaultOpacity: 180 / 255),
        footerColor: stylePrefs.readingInfo.footer.textColor(
            Color(
                int.parse('0x${textColor ?? stylePrefs.readTheme.textColor}')),
            defaultOpacity: 180 / 255),
      );

  String _infoFont(String font) {
    if (font.isNotEmpty) return font;
    final saved = stylePrefs.readerFontJson;
    if (saved == null) return '';
    return FontModel.fromJson(saved, serverPort: 0).litePath;
  }

  Map<String, dynamic>? get _webVerticalChrome {
    if (!AnxPlatform.isMacOS) return null;
    final chrome = _verticalChrome;
    return {
      ...chrome.toWebStyle(Localizations.localeOf(context)),
      for (final entry
          in {'header': chrome.headerFont, 'footer': chrome.footerFont}.entries)
        '${entry.key}FontUrl': isLocalFontFilename(entry.value)
            ? readerFontUrl(entry.value, Server().port)
            : '',
    };
  }

  OverlayEntry? contextMenuEntry;
  bool showHistory = false;
  bool canGoBack = false;
  bool canGoForward = false;
  late Book book;
  String? backgroundColor;
  String? textColor;
  Timer? styleTimer;
  String bookmarkCfi = '';
  bool bookmarkExists = false;
  WritingModeEnum writingMode = WritingModeEnum.horizontalTb;
  String? _lastSelectionContextText;
  bool _selectionClearLocked = false;
  bool _selectionClearPending = false;
  bool _readerReady = false;
  Future<bool> startAutoScroll(double speed, int session) async {
    if (!mounted ||
        !_readerReady ||
        supportsDocumentImages ||
        _chapterLoading ||
        stylePrefs.pageTurnStyle != PageTurn.scroll) {
      return false;
    }
    return await webViewController.evaluateJavascript(
            source:
                'window.setReaderAutoScroll?.({enabled: true, speed: ${speed.clamp(.1, 4)}, session: $session})') ==
        true;
  }

  Future<void>? _autoScrollStop;
  Future<void> stopAutoScroll() {
    if (!mounted || !_readerReady) return Future.value();
    // A new session can start while an earlier stop awaits its position receipt.
    late final Future<void> stopping;
    stopping = _stopAutoScroll().whenComplete(() {
      if (identical(_autoScrollStop, stopping)) _autoScrollStop = null;
    });
    return _autoScrollStop = stopping;
  }

  Future<void> _stopAutoScroll() async {
    try {
      await webViewController.callAsyncJavaScript(
          functionBody:
              'await window.stopReaderAutoScroll?.("host"); return true;');
    } catch (_) {
      // The renderer may already have been destroyed during navigation.
    }
  }

  String? _rendererRecoveryCfi;
  bool _readerLoadFailed = false;
  bool _chapterLoading = false;
  bool _chapterLoadFailed = false;
  bool _chapterFontFailed = false;
  final _translationModes = ReaderTranslationModes();
  ValueNotifier<TranslationModeEnum> get translationMode =>
      _translationModes.language;
  ValueNotifier<TranslationModeEnum> get classicalTranslationMode =>
      _translationModes.classical;
  final _translationSession = ReaderTranslationSession();
  ClassicalTranslation? _classicalTranslator;
  String? _translationIdentity;
  bool get classicalTranslation => _classicalTranslator != null;
  bool quickMarkEnabled = false;
  final _quickMarks = QuickMarkService(bookNoteDao);
  Future<QuickMarkResult> saveReflowQuickMark(
          {required DocumentReflowAnchor anchor,
          required DocumentReflowPage page,
          required String chapter}) =>
      _quickMarks.saveReflowStroke(
          bookId: book.id,
          anchor: anchor,
          page: page,
          chapter: chapter,
          color: Prefs().annotationColor);
  late final ReaderProgressSession _progress;
  Future<void>? _syncRefresh;
  bool _refreshRequested = false;
  bool _remotePositionPending = false;
  Timer? _syncRefreshRetry;
  int _syncRestoreAttempts = 0;

  Future<bool> setQuickMarkEnabled(bool enabled) async {
    if (!AnxPlatform.isMobile || !_readerReady) return false;
    removeOverlay();
    final result = await webViewController.evaluateJavascript(
        source: 'window.setQuickMarkEnabled?.($enabled, '
            '${jsonEncode('#${Prefs().annotationColor}')}, ${Prefs().quickMarkShowMenu})');
    if (!mounted) return false;
    quickMarkEnabled = result == true;
    return quickMarkEnabled;
  }

  void _quickMarkError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ModuStrings.text(context, '快速标记保存失败，请重试。',
            'Could not save the highlight. Please retry.'))));
  }

  // Scroll wheel debounce
  Timer? _scrollDebounceTimer;
  double _accumulatedScrollDelta = 0;
  static const double _scrollThreshold = 50.0;
  int _wheelInputGeneration = 0;
  Future<void> _wheelZoomQueue = Future.value();

  void zoomPdfFromWheel(int direction) {
    if (direction != 1 && direction != -1) return;
    _wheelInputGeneration++;
    _scrollDebounceTimer?.cancel();
    _accumulatedScrollDelta = 0;
    _wheelZoomQueue = _wheelZoomQueue.then((_) async {
      if (!mounted ||
          !_readerReady ||
          !AnxPlatform.isDesktop ||
          !isPdfDocument ||
          !_isTopOfNavigationStack ||
          readingPageKey.currentState?.canUseReaderWheelZoom != true) {
        return;
      }
      final zoom = (pdfZoom.value + direction * .25).clamp(1.0, 8.0);
      if (zoom != pdfZoom.value) await zoomPdfReadingView(zoom, false);
    }).catchError((Object error) {
      AnxLog.warning('Reader wheel zoom failed: ${error.runtimeType}');
    });
  }

  // to know anytime if we are on top of navigation stack
  bool get _isTopOfNavigationStack =>
      ModalRoute.of(context)?.isCurrent ?? false;

  int _pageCurlNavigation = 0;
  InAppWebViewController? _pageCurlCaptureController;
  static final _pageCurlBookExtension =
      RegExp(r'\.(epub|txt)$', caseSensitive: false);

  bool _canCapturePageCurl(InAppWebViewController controller, int navigation) =>
      mounted &&
      _brightnessWebViewReady &&
      _readerReady &&
      navigation == _pageCurlNavigation &&
      identical(controller, webViewController) &&
      _isTopOfNavigationStack &&
      !supportsDocumentImages &&
      _pageCurlBookExtension.hasMatch(widget.book.filePath) &&
      stylePrefs.pageCurl &&
      stylePrefs.pageTurnStyle == PageTurn.slide &&
      !Prefs().enableJsForEpub &&
      !Prefs().eInkMotionDisabled &&
      !MediaQuery.disableAnimationsOf(context);

  Future<String?> _capturePageCurl(
      InAppWebViewController controller,
      Uri readerUrl,
      int navigation,
      JavaScriptHandlerFunctionData caller) async {
    final origin = caller.origin.uriValue;
    if (!caller.isMainFrame ||
        caller.args.isNotEmpty ||
        origin.scheme != readerUrl.scheme ||
        origin.authority != readerUrl.authority ||
        caller.requestUrl.uriValue != readerUrl ||
        identical(_pageCurlCaptureController, controller) ||
        !_canCapturePageCurl(controller, navigation)) {
      return null;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
    final size = box.size;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final longestEdge = size.longestSide * pixelRatio;
    final pixels = size.width * size.height * pixelRatio * pixelRatio;
    // Windows captures the viewport at its original resolution. Android
    // records a bounded hardware frame directly from the reader WebView.
    if (!pixels.isFinite ||
        longestEdge <= 0 ||
        (AnxPlatform.isWindows &&
            (longestEdge > 2560 || pixels > 4 * 1024 * 1024)) ||
        (AnxPlatform.isAndroid && pixels > 8 * 1024 * 1024)) {
      return null;
    }
    _pageCurlCaptureController = controller;
    try {
      final bytes = AnxPlatform.isAndroid
          ? await const MethodChannel('com.modu.reader/page_curl')
              .invokeMethod<Uint8List>('capture', controller.getViewId())
          : await controller.takeScreenshot(
              screenshotConfiguration: ScreenshotConfiguration(
                snapshotWidth: size.width * (1440 / longestEdge).clamp(0.0, 1.0),
                compressFormat: CompressFormat.JPEG,
                quality: 78,
                afterScreenUpdates: false,
              ),
            );
      if (!_canCapturePageCurl(controller, navigation) ||
          bytes == null ||
          bytes.length < 3 ||
          bytes.length > 320 * 1024 ||
          bytes[0] != 0xff ||
          bytes[1] != 0xd8) {
        return null;
      }
      return 'data:image/jpeg;base64,${base64Encode(bytes)}';
    } catch (_) {
      return null;
    } finally {
      if (identical(_pageCurlCaptureController, controller)) {
        _pageCurlCaptureController = null;
      }
    }
  }

  Future<bool?> requestNativeFocus() async {
    if (!mounted || !_readerReady || !_isTopOfNavigationStack) return false;
    return webViewController.requestFocus();
  }

  void prevPage() {
    if (readingPageKey.currentState?.isReflowActive == true) {
      unawaited(readingPageKey.currentState!.reflowReader?.turn(-1));
      return;
    }
    webViewController.evaluateJavascript(source: 'prevPage(); void 0;');
  }

  Future<Map<String, dynamic>> analyzeDocument() async {
    if (!_readerReady) throw StateError('Reader is not ready');
    final result = await webViewController.callAsyncJavaScript(
      functionBody: 'return await window.analyzeReaderDocument();',
    );
    if (result?.error != null || result?.value is! Map) {
      throw StateError('Document inspection failed');
    }
    final analysis = Map<String, dynamic>.from(result!.value as Map);
    final kind = analysis['kind'];
    if (kind is String) {
      // This shelf hint must never block document tools if cache storage fails.
      try {
        await DocumentTypeStore(Prefs().prefs).saveDetected(cssBookKey, kind);
        Prefs().notifyExternalChange();
      } catch (_) {}
    }
    return analysis;
  }

  void cancelDocumentAnalysis() {
    if (!_readerReady || !mounted) return;
    unawaited(webViewController
        .evaluateJavascript(
            source: 'window.cancelDocumentAnalysis?.(); void 0;')
        .catchError((_) => null));
  }

  Future<Map<String, dynamic>> pdfRegionInfo(int? page) => _pdfPreviewCall(
      'return await window.getPdfRegionInfo(page);', {'page': page});

  Future<Map<String, dynamic>> epubImageInfo(int? page) => _pdfPreviewCall(
      'return await window.getEpubImageInfo(page);', {'page': page});

  void cancelEpubImageRender({bool close = false}) {
    if (!_readerReady || !mounted) return;
    unawaited(webViewController
        .evaluateJavascript(
            source: close
                ? 'window.closeEpubImagePreview?.(); void 0;'
                : 'window.cancelEpubImageRender?.(); void 0;')
        .catchError((_) => null));
  }

  // Guard with `mounted` so the reading-info bar can be built by widget tests
  // that construct this state without mounting an EpubPlayer/WebView. A
  // detached state has no `widget`, so treating it as a non-PDF document is
  // both safe and matches the EPUB-only test fixtures. When mounted (all real
  // builds) this is behaviorally identical to the unguarded check.
  bool get isPdfDocument =>
      mounted && widget.book.filePath.toLowerCase().endsWith('.pdf');
  final documentReadingMode = ValueNotifier(DocumentReadingMode.standard);
  final pdfNumbering = ValueNotifier(const PdfPageNumbering());
  final pdfAutomaticNumbering = ValueNotifier<PdfPageNumbering?>(null);
  List<PdfPageBreak>? pdfPageBreaks = const [];
  bool _pdfNumberingLoaded = false;

  String? get currentPdfPageLabel =>
      currentChapter > 0 && pdfNumbering.value.hasLabels
          ? pdfNumbering.value.labelAt(currentChapter)
          : null;

  String get displayChapterTitle {
    final label = currentPdfPageLabel;
    if (label != null && chapterHref.startsWith('pdf-page:')) {
      return ModuStrings.text(context, '第 $label 页', 'Page $label');
    }
    return chapterTitle;
  }

  void _updatePdfNumbering() {
    pdfNumbering.value = pdfPageBreaks == null
        ? pdfAutomaticNumbering.value ?? const PdfPageNumbering()
        : PdfPageNumbering(breaks: pdfPageBreaks!);
    setState(() {});
  }

  Future<void> _loadPdfNumbering() async {
    if (_pdfNumberingLoaded || !_readerReady || totalChapters < 1) return;
    _pdfNumberingLoaded = true;
    final saved =
        PdfReadingStateStore(Prefs().prefs).readPageBreaks(cssBookKey);
    pdfPageBreaks = saved == null
        ? null
        : PdfPageBreak.read(saved, totalChapters) ?? const [];
    _updatePdfNumbering();
    Map<String, dynamic> data;
    try {
      data = await _pdfPreviewCall(
          'return await window.getPdfPageNumbering();', {});
    } catch (_) {
      data = {};
    }
    if (!mounted) return;
    pdfAutomaticNumbering.value =
        PdfPageNumbering.automatic(data, totalChapters);
    if (pdfPageBreaks == null) _updatePdfNumbering();
  }

  Future<void> savePdfPageBreaks(List<PdfPageBreak>? breaks) async {
    await PdfReadingStateStore(Prefs().prefs).savePageBreaks(
        cssBookKey, breaks?.map((entry) => entry.toJson()).toList());
    if (!mounted) return;
    pdfPageBreaks = breaks;
    _updatePdfNumbering();
  }

  final pdfZoom = ValueNotifier<double>(1);
  Color? _comicInfoColor;

  void _updatePdfZoom(double value) {
    final crossed = (pdfZoom.value > 1) != (value > 1);
    pdfZoom.value = value;
    if (crossed) readingPageKey.currentState?.refreshDocumentReaderActivity();
  }

  bool get isImageEpub =>
      documentReadingMode.value == DocumentReadingMode.imageEpub;
  bool get supportsDocumentImages => documentReadingMode.value.hasDocumentMenu;
  bool get supportsBookImages =>
      !supportsDocumentImages &&
      DocumentReadingMode.supportsImageBook(widget.book.filePath);

  Future<void> openBookImages() async {
    if (!mounted || !supportsBookImages) return;
    if (!_readerReady) {
      AnxToast.show(ModuStrings.text(context, '请等待正文载入。', 'Wait for the book to load.'));
      return;
    }
    try {
      await webViewController.evaluateJavascript(
          source: 'window.openBookImageGallery(); void 0;');
    } catch (_) {
      if (mounted) {
        AnxToast.show(ModuStrings.text(context, '无法打开全书图片，请重试。',
            'Could not open the gallery. Please retry.'));
      }
    }
  }

  final einkRefresh = EinkRefresh();
  bool _documentReaderActive = false;
  bool _lastEinkMotionDisabled = Prefs().eInkMotionDisabled;
  bool _lastEinkMode = Prefs().eInkMode;
  late final _einkPageRefresh = EinkPageRefreshScheduler(() async {
    await WidgetsBinding.instance.endOfFrame;
    return einkRefresh.refresh(
        canRefresh: () =>
            mounted &&
            _documentReaderActive &&
            Prefs().eInkMode &&
            Prefs().eInkRefreshPages > 0);
  });

  void _configureEinkPreferences() {
    if (_lastEinkMode != Prefs().eInkMode) {
      _lastEinkMode = Prefs().eInkMode;
      if (mounted && _readerReady) refreshReadingTheme();
    }
    final disableMotion = Prefs().eInkMotionDisabled;
    if (mounted && _readerReady && _lastEinkMotionDisabled != disableMotion) {
      _lastEinkMotionDisabled = disableMotion;
      changePageTurnStyle(stylePrefs.pageTurnStyle);
    }
    _einkPageRefresh.configure(
        active: mounted &&
            _documentReaderActive &&
            Prefs().eInkMode,
        interval: Prefs().eInkRefreshPages);
  }

  Future<bool> refreshEinkScreen() async {
    if (!mounted || !Prefs().eInkMode) return false;
    final success = await einkRefresh.refresh(
        canRefresh: () =>
            mounted && Prefs().eInkMode);
    if (success) _einkPageRefresh.reset();
    return success;
  }

  void _observeEinkPage(Map<String, dynamic> location) {
    final page = einkPageKey(location, document: supportsDocumentImages);
    if (page == null) return;
    _configureEinkPreferences();
    _einkPageRefresh.observe(page,
        readingAction: location['readingAction'] == true);
  }

  void setDocumentReaderActive(bool active) {
    active = active &&
        (readingPageKey.currentState?.isReflowReading != true ||
            readingPageKey.currentState?.isComparingDocument == true);
    _documentReaderActive = active;
    _configureMangaReader();
    _configureEinkPreferences();
    final keyboardActive =
        active && readingPageKey.currentState?.isReflowActive != true;
    if (!_readerReady || !mounted) return;
    final verticalKeys = AnxPlatform.isDesktop
        ? readerPageShortcuts(vertical: true, stylePrefs: stylePrefs)
        : null;
    unawaited(webViewController
        .evaluateJavascript(
            source:
                'window.setDocumentReaderActive?.($active, $keyboardActive, ${jsonEncode(verticalKeys)}); void 0;')
        .catchError((_) => null));
  }

  bool get pdfPanelReading {
    if (!supportsDocumentImages) return false;
    final store = PdfReadingStateStore(Prefs().prefs);
    return !store.hasSavedMode(cssBookKey) ||
        store.read(cssBookKey)['enabled'] == true;
  }

  PdfReadingView get pdfReadingView {
    final view = PdfReadingStateStore(Prefs().prefs).readView(cssBookKey);
    return view.copyWith(
        display: view.display
            .change('grayscale', false)
            .change('swipeMenu', false)
            .change('autoSeconds', 0)
            .change('tapPan', false));
  }

  Future<String> _translateReaderText(
      String text, ReaderTranslationSession session, int generation,
      {required LangListEnum from, bool prefetch = false}) {
    final service = Prefs().fullTextTranslateService;
    final to = Prefs().fullTextTranslateTo;
    final provider = service.provider;
    return session.translate(
        generation,
        (runner) => switch (provider) {
              AiTranslateProvider provider => provider.translateStream(
                  text, from, to,
                  isFullText: true, requestRunner: runner),
              MicrosoftFreeTranslateProvider provider =>
                provider.translateStream(text, from, to,
                    isFullText: true, whenCancelled: runner.whenCancelled),
              OfficialApiTranslateProvider provider => provider.translateStream(
                  text, from, to,
                  isFullText: true, whenCancelled: runner.whenCancelled),
              DeepLTranslateProvider provider => provider.translateStream(
                  text, from, to,
                  isFullText: true, whenCancelled: runner.whenCancelled),
              GoogleApiTranslateProvider provider => provider.translateStream(
                  text, from, to,
                  isFullText: true, whenCancelled: runner.whenCancelled),
              _ => provider.translateStream(text, from, to, isFullText: true),
            },
        prefetch: prefetch);
  }

  var mangaSettings = (recognize: false, translate: false);
  bool get mangaRecognition =>
      OcrModels.supported.contains(OcrModels.manga) && mangaSettings.recognize;
  OcrModelSpec get documentOcrModel =>
      mangaRecognition ? OcrModels.manga : OcrModels.byId(Prefs().ocrModelId);
  bool get documentOcrVertical =>
      mangaRecognition || Prefs().ocrVerticalEnabled;
  int _mangaEpoch = 0;
  String _mangaMode = 'off';
  int? _mangaRequest;
  late final _mangaReader = MangaPageReader(
    recognize: (page, token) => _ocrPrecache.runForeground(() =>
        token.runPage(Prefs().ocrPageTimeout, (pageToken) async {
          pageToken.check();
          final store = OcrModelStore(model: OcrModels.manga);
          try {
            if (!await store.available()) throw ReflowModelUnavailable();
            pageToken.check();
            final image = await renderPdfRegion({
              'page': page,
              'region': {'x': 0, 'y': 0, 'width': 1, 'height': 1},
              'rotation': 0,
              'width': 2048,
              'height': 2048,
              if (isImageEpub) 'source': 'epub',
            });
            pageToken.check();
            final data = image['dataUrl'];
            const prefix = 'data:image/png;base64,';
            if (image['page'] != page ||
                data is! String ||
                !data.startsWith(prefix) ||
                data.length > 16000000) {
              throw const FormatException('Invalid manga page image');
            }
            return await LocalOcrService().recognizeWithRegions(
                base64Decode(data.substring(prefix.length)), store, pageToken,
                vertical: true);
          } finally {
            store.close();
          }
        },
            cancelRender:
                isImageEpub ? cancelEpubImageRender : cancelPdfRegionRender)),
    translate: (text, session, generation) => _translateReaderText(
        text, session, generation,
        from: LangListEnum.japanese),
  );

  Future<void> setMangaSettings({bool? recognize, bool? translate}) async {
    final book = widget.book;
    if (recognize == true) {
      final model = OcrModelStore(model: OcrModels.manga);
      try {
        if (!await model.available()) throw ReflowModelUnavailable();
      } finally {
        model.close();
      }
    }
    final store = DocumentReadingModeStore(Prefs().prefs);
    await store.setMangaSettings(book,
        recognize: recognize, translate: translate);
    if (!mounted) return;
    mangaSettings = store.mangaSettings(book);
    _configureOcrPrecache();
    _configureMangaReader();
  }

  void _configureMangaReader() {
    if (!_readerReady || !mounted) return;
    final enabled = _documentReaderActive &&
        supportsDocumentImages &&
        mangaRecognition &&
        !_ocrPrecache.paused;
    final mode = !enabled
        ? 'off'
        : mangaSettings.translate
            ? 'translate'
            : 'read';
    if (mode == _mangaMode) return;
    _mangaMode = mode;
    final epoch = ++_mangaEpoch;
    unawaited(_mangaReader.cancel());
    unawaited(webViewController
        .evaluateJavascript(
            source: 'window.setMangaReader?.(\'$mode\', $epoch); void 0;')
        .catchError((_) => null));
  }

  bool get documentForceOcr =>
      DocumentReadingModeStore(Prefs().prefs).forceOcr(widget.book);

  Future<void> setDocumentForceOcr(bool enabled) async {
    await pauseDocumentOcrCache();
    try {
      await DocumentReadingModeStore(Prefs().prefs)
          .setForceOcr(widget.book, enabled);
      // Drop the completed-window bookkeeping, not saved text or revisions.
      _ocrPrecache.update(_ocrPrecachePage, 0);
    } finally {
      resumeDocumentOcrCache();
    }
  }

  int _ocrPrecachePage = -1;
  int? _ocrPrecacheTotal;
  DocumentOcrPrecache get ocrPrecache => _ocrPrecache;
  late final DocumentOcrPrecache _ocrPrecache = DocumentOcrPrecache(
      cachedPages: (start, count) => DocumentReflowStore(cssBookKey)
          .cachedPages(start, count,
              forceOcr: documentForceOcr,
              ocrProfile: documentOcrModel.readingProfile(documentOcrVertical)),
      canRun: () =>
          mounted &&
          _readerReady &&
          supportsDocumentImages &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed) &&
          ModalRoute.of(context)?.isCurrent == true,
      load: (page, cancel) async {
        final store = DocumentReflowStore(cssBookKey);
        final forceOcr = documentForceOcr;
        final spec = documentOcrModel;
        final vertical = documentOcrVertical;
        final saved = await store.read(page, '');
        if (saved != null &&
            (!forceOcr || saved.ocr) &&
            saved.acceptsOcrProfile(spec.readingProfile(vertical))) {
          return;
        }
        cancel.check();
        final info = await documentReflowInfo(page);
        cancel.check();
        if (info['page'] != page ||
            info['total'] is! num ||
            page >= (info['total'] as num)) {
          throw const FormatException('Invalid precache page');
        }
        final model = OcrModelStore(model: spec);
        try {
          await loadDocumentReflowPage(
              vertical: vertical,
              forceOcr: forceOcr,
              info: info,
              store: store,
              model: model,
              cancel: cancel,
              timeout: Prefs().ocrPageTimeout,
              cancelRender:
                  isImageEpub ? cancelEpubImageRender : cancelPdfRegionRender,
              progress: (done, total) =>
                  _ocrPrecache.reportProgress(done, total),
              extract: extractDocumentText,
              render: (request) => renderPdfRegion(
                  {...request, if (isImageEpub) 'source': 'epub'}),
              recognize: (bytes, token, progress) => LocalOcrService()
                  .recognizeWithRegions(bytes, model, token,
                      vertical: vertical, progress: progress));
        } finally {
          model.close();
        }
      });
  Future<void> pauseDocumentOcrCache({bool cancelRunning = true}) async {
    final paused = _ocrPrecache.pause(cancelRunning: cancelRunning);
    _configureMangaReader();
    await Future.wait([paused, _mangaReader.cancel()]);
  }

  void resumeDocumentOcrCache() {
    _configureOcrPrecache();
    _ocrPrecache.resume();
    _configureMangaReader();
  }

  void updateDocumentOcrCachePage(int page, int total) {
    _ocrPrecachePage = page;
    _ocrPrecacheTotal = total;
    _configureOcrPrecache();
  }

  String _ocrPrecacheProfile = '';
  void _configureOcrPrecache() {
    final profile = documentOcrModel.readingProfile(documentOcrVertical);
    if (profile != _ocrPrecacheProfile) {
      _ocrPrecacheProfile = profile;
      _ocrPrecache.update(_ocrPrecachePage, 0);
    }
    _ocrPrecache.update(
        _ocrPrecachePage,
        supportsDocumentImages && Prefs().ocrPrecacheEnabled
            ? Prefs().ocrPrecachePages
            : 0,
        totalPages: _ocrPrecacheTotal);
  }

  Future<void> setPdfReadingView(PdfReadingView view) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    final previous = pdfReadingView;
    Future<void> apply(PdfReadingView value) async {
      final result = await webViewController.callAsyncJavaScript(
          functionBody: 'return await window.setPdfReadingView(value);',
          arguments: {'value': value.toJson()});
      if (result?.error != null || result?.value != true) {
        throw StateError('PDF viewport could not be applied');
      }
    }

    await apply(view);
    try {
      await readingPageKey.currentState
          ?.setDocumentRotation(view.screenRotation);
      await PdfReadingStateStore(Prefs().prefs)
          .saveView(cssBookKey, view, enabled: pdfPanelReading);
      _updatePdfZoom(view.zoom);
      final infoColor = comicInfoColor(view.theme);
      if (mounted && infoColor != _comicInfoColor) {
        setState(() => _comicInfoColor = infoColor);
      }
    } catch (_) {
      await apply(previous);
      await readingPageKey.currentState
          ?.setDocumentRotation(previous.screenRotation);
      rethrow;
    }
  }

  Future<void> zoomPdfReadingView(double zoom, bool reset) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    if (!zoom.isFinite) throw ArgumentError.value(zoom, 'zoom');
    zoom = zoom.clamp(1.0, 8.0);
    final result = await webViewController.callAsyncJavaScript(
        functionBody: 'return window.zoomPdfReadingView(zoom, reset);',
        arguments: {'zoom': zoom, 'reset': reset});
    if (result?.error != null || result?.value != true) {
      throw StateError('PDF zoom failed');
    }
    _updatePdfZoom(zoom);
  }

  Future<void> setPdfBoxZoom(bool enabled) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    final result = await webViewController.callAsyncJavaScript(
        functionBody: 'return window.setPdfBoxZoom(enabled);',
        arguments: {'enabled': enabled});
    if (result?.error != null || result?.value != true) {
      throw StateError('PDF rectangle zoom failed');
    }
  }

  Future<void> panPdfReadingView(double dx, double dy) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    final result = await webViewController.callAsyncJavaScript(
        functionBody: 'return window.panPdfReadingView(dx, dy);',
        arguments: {'dx': dx, 'dy': dy});
    if (result?.error != null || result?.value != true) {
      throw StateError('PDF viewport could not be moved');
    }
  }

  Future<void> setPdfPanelReading(bool enabled) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    if (!supportsDocumentImages) {
      throw StateError('Original-page mode is unavailable');
    }
    final previous = pdfPanelReading;
    final config = DocumentLayoutStore(Prefs().prefs).read(cssBookKey);
    await _applyPdfLayout(config, enabled);
    try {
      await PdfReadingStateStore(Prefs().prefs).setEnabled(cssBookKey, enabled);
    } catch (_) {
      await _applyPdfLayout(config, previous);
      rethrow;
    }
  }

  Future<void> savePdfLayout(DocumentLayoutConfig config) async {
    final store = DocumentLayoutStore(Prefs().prefs);
    final previous = store.read(cssBookKey);
    await store.save(cssBookKey, config);
    try {
      if (pdfPanelReading && mounted) await _applyPdfLayout(config, true);
    } catch (_) {
      await store.save(cssBookKey, previous);
      rethrow;
    }
  }

  Future<void> _applyPdfLayout(
      DocumentLayoutConfig config, bool enabled) async {
    final result = await webViewController.callAsyncJavaScript(
        functionBody:
            'return await window.setPdfReadingLayout(config, enabled, view);',
        arguments: {
          'config': config.toJson(),
          'enabled': enabled,
          'view': pdfReadingView.toJson()
        });
    if (result?.error != null || result?.value != true) {
      throw StateError('PDF reading layout could not be applied');
    }
  }

  Future<Map<String, dynamic>> renderPdfRegion(Map<String, dynamic> request) =>
      _pdfPreviewCall('return await window.renderPdfRegion(request);',
          {'request': request});

  Future<Map<String, dynamic>> extractDocumentText(
          Map<String, dynamic> request) =>
      _pdfPreviewCall('return await window.extractDocumentText(request);',
          {'request': request});

  Future<Map<String, dynamic>> documentReflowInfo(int? page) => _pdfPreviewCall(
          'return await window.getDocumentReflowInfo(page, config, enabled, imageEpub, hideWatermarks);',
          {
            'page': page,
            'config':
                DocumentLayoutStore(Prefs().prefs).read(cssBookKey).toJson(),
            'enabled': pdfPanelReading,
            'imageEpub': isImageEpub,
            'hideWatermarks': pdfReadingView.display.hideWatermarks,
          });

  Future<Map<String, dynamic>> _pdfPreviewCall(
      String body, Map<String, dynamic> arguments) async {
    if (!_readerReady || !mounted) throw StateError('Reader is not ready');
    final result = await webViewController.callAsyncJavaScript(
        functionBody: body, arguments: arguments);
    if (result?.error != null || result?.value is! Map) {
      throw StateError('PDF preview failed');
    }
    return Map<String, dynamic>.from(result!.value as Map);
  }

  void cancelPdfRegionRender({bool close = false}) {
    if (!_readerReady || !mounted) return;
    unawaited(webViewController
        .evaluateJavascript(
            source: close
                ? 'window.closePdfRegionPreview?.(); void 0;'
                : 'window.cancelPdfRegionRender?.(); void 0;')
        .catchError((_) => null));
  }

  void nextPage() {
    if (readingPageKey.currentState?.isReflowActive == true) {
      unawaited(readingPageKey.currentState!.reflowReader?.turn(1));
      return;
    }
    webViewController.evaluateJavascript(source: 'nextPage(); void 0;');
  }

  void prevChapter() {
    if (readingPageKey.currentState?.isReflowActive == true) {
      unawaited(
          readingPageKey.currentState!.reflowReader?.turnOriginalPage(-1));
      return;
    }
    webViewController.evaluateJavascript(source: '''
      prevSection(); void 0;
      ''');
  }

  void nextChapter() {
    if (readingPageKey.currentState?.isReflowActive == true) {
      unawaited(readingPageKey.currentState!.reflowReader?.turnOriginalPage(1));
      return;
    }
    webViewController.evaluateJavascript(source: '''
      nextSection(); void 0;
      ''');
  }

  Future<void> setTranslationMode(TranslationModeEnum mode) async {
    await translateCurrentChapter(mode);
  }

  bool _translationPrefetchForeground = false;
  int _translationPrefetchPages = 0;

  void setTranslationPrefetchForeground(bool foreground) {
    if (_translationPrefetchForeground == foreground) return;
    _translationPrefetchForeground = foreground;
    _configureTranslationPrefetch();
  }

  int _requestedTranslationPrefetchPages() {
    if (!_translationSession.enabled || !_translationPrefetchForeground) {
      return 0;
    }
    final classical = classicalTranslation;
    final pages = classical
        ? Prefs().classicalTranslationPrefetchPages
        : Prefs().languageTranslationPrefetchPages;
    if (pages == 0) return 0;
    final identity = fullTextTranslationIdentity(
        classical: classical ? ClassicalTranslation.current() : null);
    return identity == _translationIdentity ? pages : 0;
  }

  void _configureTranslationPrefetch() {
    final pages = _requestedTranslationPrefetchPages();
    if (pages == _translationPrefetchPages) return;
    _translationPrefetchPages = pages;
    _translationSession.cancelPrefetch();
    if (!_readerReady || !mounted) return;
    unawaited(webViewController
        .evaluateJavascript(
            source:
                'reader.view.setTranslationPrefetchPages?.($pages); void 0;')
        .catchError((_) => null));
  }

  String? _appliedTranslationTextStyle;
  void _configureTranslationTextStyle() {
    final value = classicalTranslation
        ? Prefs().classicalTranslationTextStyle
        : Prefs().languageTranslationTextStyle;
    if (!_readerReady ||
        (classicalTranslationMode.value == TranslationModeEnum.off &&
            translationMode.value == TranslationModeEnum.off) ||
        _appliedTranslationTextStyle == value) {
      return;
    }
    _appliedTranslationTextStyle = value;
    unawaited(webViewController
        .evaluateJavascript(
            source:
                'reader.view.setTranslationTextStyle?.(${jsonEncode(TranslationTextStyle.decode(value).webStyle(Server().port))}); void 0;')
        .catchError((_) {
      _appliedTranslationTextStyle = null;
      return null;
    }));
  }

  Future<void> translateCurrentChapter(
    TranslationModeEnum mode, {
    bool force = false,
    bool classical = false,
  }) async {
    var keepSession = false;
    if (mode != TranslationModeEnum.off) {
      final translator = classical ? ClassicalTranslation.current() : null;
      final identity = fullTextTranslationIdentity(classical: translator);
      force = force || identity != _translationIdentity;
      final previous =
          classical ? classicalTranslationMode.value : translationMode.value;
      keepSession = !force &&
          _translationSession.enabled &&
          previous != TranslationModeEnum.off &&
          previous != mode;
      _classicalTranslator = translator;
      _translationIdentity = identity;
    }
    final generation = keepSession
        ? _translationSession.generation
        : mode == TranslationModeEnum.off
            ? (_translationSession..stop()).generation
            : _translationSession.start();
    _translationModes.update(mode, isClassical: classical);
    // A persisted display preference is not permission to resume API requests.
    Prefs().setBookTranslationMode(widget.book.id, TranslationModeEnum.off);
    final style = classical
        ? Prefs().classicalTranslationTextStyle
        : Prefs().languageTranslationTextStyle;
    try {
      final result = await webViewController.callAsyncJavaScript(
        functionBody: '''
        if (typeof reader === 'undefined' ||
            typeof reader.view === 'undefined' ||
            !reader.view.setTranslationMode) {
          return false;
        }
        if (!$keepSession) await reader.view.setTranslationMode('off');
        reader.view.setTranslationTextStyle?.(${jsonEncode(TranslationTextStyle.decode(style).webStyle(Server().port))});
        if (${force ? 'true' : 'false'}) {
          if (reader.view.clearTranslations) {
            reader.view.clearTranslations();
          }
        }
        await reader.view.setTranslationMode(${jsonEncode(mode.code)}, $generation,
          ${jsonEncode(classical ? 'zh-CN' : Prefs().fullTextTranslateTo.code)});
        return true;
      ''',
      );
      if (result?.value != true) {
        throw StateError('Translation is not available for this book');
      }
      _appliedTranslationTextStyle = style;
      _configureTranslationTextStyle();
      _configureTranslationPrefetch();
    } catch (_) {
      if (_translationSession.generation == generation) {
        _translationSession.stop();
        _translationModes.update(TranslationModeEnum.off,
            isClassical: classical);
        _configureTranslationPrefetch();
      }
      rethrow;
    }
  }

  Future<void> goToPercentage(double value) async {
    readingPageKey.currentState?.activateOriginalDocumentPane();
    if (readingPageKey.currentState?.isComparingDocument != true) {
      await readingPageKey.currentState?.closeDocumentReflow();
    }
    await webViewController.evaluateJavascript(source: '''
      goToPercent($value); 
      ''');
  }

  void setSelectionClearLocked(bool locked, {bool preserveOverlay = false}) {
    _selectionClearLocked = locked;
    // Opening a Flutter confirmation may clear the WebView's native selection.
    // The toolbar still owns a valid snapshot, including after cancellation.
    if (!locked && preserveOverlay) _selectionClearPending = false;
    if (!locked && _selectionClearPending) {
      _selectionClearPending = false;
      _lastSelectionContextText = null;
      removeOverlay();
    }
  }

  void reflowSelectionInvalidated() {
    if (_selectionClearLocked) {
      _selectionClearPending = true;
      return;
    }
    removeOverlay();
  }

  void changeTheme(ReadTheme readTheme) {
    if (!mounted) return;
    if (Prefs().eInkMode || Prefs().readingNightMode) {
      readTheme = readingThemeForDisplay(stylePrefs, isDarkMode: isDarkMode);
    }
    setState(() {
      textColor = readTheme.textColor;
      backgroundColor = readTheme.backgroundColor;
    });

    String bc = convertDartColorToJs(readTheme.backgroundColor);
    String tc = convertDartColorToJs(readTheme.textColor);

    webViewController.evaluateJavascript(source: '''
      changeStyle({
        backgroundColor: '#$bc',
        fontColor: '#$tc',
        readingNightMode: ${!Prefs().eInkMode && Prefs().readingNightMode},
        eInkMode: ${Prefs().eInkMode},
        verticalPageChrome: ${jsonEncode(_webVerticalChrome)},
        backgroundImage: ${jsonEncode(readingBackgroundForDisplay(stylePrefs, isDarkMode: isDarkMode))},
        bgimgBlur: ${stylePrefs.bgimg.blur},
        bgimgOpacity: ${stylePrefs.bgimg.opacity},
        bgimgFit: '${stylePrefs.bgimgFit.code}',
        bgimgAlignment: '${stylePrefs.bgimg.alignment.name}',
      })
      ''');
  }

  String? _appliedFilterSignature;

  void changeStyle(BookStyle? bookStyle) {
    if (mounted) setState(() {});
    styleTimer?.cancel();
    styleTimer = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      final signature = jsonEncode(Prefs()
          .textFiltersForBook(cssBookKey)
          .map((p) => p.toJson())
          .toList());
      if (_appliedFilterSignature != null &&
          _appliedFilterSignature != signature &&
          _hasNarrationSession) {
        await TtsHandler().stop();
      }
      _appliedFilterSignature = signature;
      if (!mounted) return;
      final bgimgUrl =
          readingBackgroundForDisplay(stylePrefs, isDarkMode: isDarkMode);
      BookStyle style = bookStyle ?? stylePrefs.bookStyle;
      webViewController.evaluateJavascript(source: '''
      changeStyle({
        fontSize: ${style.fontSize},
        eInkMode: ${Prefs().eInkMode},
        eInkDisableAnimations: ${Prefs().eInkDisableAnimations},
        readingNightMode: ${!Prefs().eInkMode && Prefs().readingNightMode},
        mobileImageFit: ${AnxPlatform.isMobile},
        readerPlatform: ${jsonEncode(AnxPlatform.type.name)},
        mobileTouchPaging: ${AnxPlatform.isMobile},
        desktopPageInput: ${AnxPlatform.isDesktop},
        desktopZoomModifier: '${AnxPlatform.isMacOS ? 'meta' : 'ctrl'}',
        keyboardShortcutTurnPage: ${stylePrefs.keyboardShortcutTurnPage},
        readerShortcuts: ${jsonEncode(readerPageShortcuts(stylePrefs: stylePrefs))},
        verticalReaderShortcuts: ${jsonEncode(AnxPlatform.isDesktop ? readerPageShortcuts(vertical: true, stylePrefs: stylePrefs) : null)},
        tapOnlyPageTurn: ${stylePrefs.tapOnlyPageTurn},
        longPressSelectParagraph: ${stylePrefs.longPressSelectParagraph},
        doubleClickDeleteMark: ${stylePrefs.doubleClickDeleteMark},
        selectionLocale: ${jsonEncode(Prefs().effectiveLocale.toLanguageTag())},
        selectionSafeInsets: ${jsonEncode(_selectionSafeInsets)},
        scrollPagePercent: ${stylePrefs.scrollPagePercent},
        scrollAutoAlign: ${stylePrefs.scrollAutoAlign},
        continuousScroll: ${stylePrefs.continuousScroll},
        spacing: ${style.lineHeight},
        fontWeight: ${style.fontWeight},
        simulateBold: ${style.simulateBold},
        paragraphSpacing: ${style.paragraphSpacing},
        topMargin: ${style.topMargin},
        bottomMargin: ${style.bottomMargin},
        sideMargin: ${style.sideMargin},
        letterSpacing: ${style.letterSpacing},
        textIndent: ${style.indent},
        maxColumnCount: ${style.maxColumnCount},
        columnThreshold: ${style.columnThreshold},
        writingMode: '${stylePrefs.writingMode.code}',
        verticalPageInsets: ${jsonEncode(_verticalGeometry.toJson())},
        verticalPageChrome: ${jsonEncode(_webVerticalChrome)},
        ignoreBlankParagraphs: ${stylePrefs.ignoreBlankParagraphs},
        verticalRedFrame: ${stylePrefs.verticalRedFrame},
        textAlign: '${stylePrefs.textAlignment.code}',
        backgroundImage: ${jsonEncode(bgimgUrl)},
        bgimgBlur: ${stylePrefs.bgimg.blur},
        bgimgOpacity: ${stylePrefs.bgimg.opacity},
        bgimgFit: '${stylePrefs.bgimgFit.code}',
        bgimgAlignment: '${stylePrefs.bgimg.alignment.name}',
        customTextFilters: ${jsonEncode(Prefs().textFiltersForBook(cssBookKey).map((p) => p.toJson()).toList())},
        customCSS: ${jsonEncode(Prefs().customCssForBook(cssBookKey))},
        customHighlightRules: ${jsonEncode(Prefs().customHighlightRulesForBook(cssBookKey))},
        customCSSEnabled: ${Prefs().customCssSelection(cssBookKey).enabled},
        useBookStyles: ${stylePrefs.useBookStyles},
        headingFontSize: ${style.headingFontSize},
        headingSpacing: ${style.headingSpacing},
        codeHighlightTheme: '${stylePrefs.codeHighlightTheme.code}',
      })
      ''');
    });
  }

  void changeBgimgEffect() {
    if (!mounted) return;
    final bgimg = stylePrefs.bgimg;
    final bgimgUrl =
        readingBackgroundForDisplay(stylePrefs, isDarkMode: isDarkMode);
    webViewController.evaluateJavascript(source: '''
      changeStyle({
        backgroundImage: ${jsonEncode(bgimgUrl)},
        bgimgBlur: ${bgimg.blur},
        readingNightMode: ${!Prefs().eInkMode && Prefs().readingNightMode},
        bgimgOpacity: ${bgimg.opacity},
        bgimgFit: '${stylePrefs.bgimgFit.code}',
        bgimgAlignment: '${bgimg.alignment.name}',
      })
    ''');
  }

  void changeReadingRules(ReadingRules readingRules) {
    webViewController.evaluateJavascript(source: '''
      readingFeatures({
        convertChineseMode: '${readingRules.convertChineseMode.name}',
        bionicReadingMode: ${readingRules.bionicReading},
      })
    ''');
  }

  void changeFont(FontModel font) {
    webViewController.evaluateJavascript(source: '''
      changeStyle({
        fontName: ${jsonEncode(font.name)},
        fontPath: ${jsonEncode(font.path)},
      })
    ''');
  }

  void changeEnglishFont(FontModel? font) {
    webViewController.evaluateJavascript(source: '''
      changeStyle({
        englishFontName: ${jsonEncode(font?.name)},
        englishFontPath: ${jsonEncode(font?.path)},
      })
    ''');
  }

  void changePageTurnStyle(PageTurn pageTurnStyle) {
    readingPageKey.currentState?.stopAutoScroll();
    webViewController.evaluateJavascript(source: '''
      changeStyle({
        pageTurnStyle: '${pageTurnStyle.name}',
        pageCurl: ${stylePrefs.pageCurl},
        eInkMode: ${Prefs().eInkMode},
        eInkDisableAnimations: ${Prefs().eInkDisableAnimations},
      })
    ''');
  }

  void changeScrollPagePercent(int percent) {
    // Input distance only: do not restyle/reflow the chapter or move its CFI.
    webViewController.evaluateJavascript(
        source: 'window.setScrollPagePercent(${percent.clamp(80, 100)});');
  }

  void changeScrollAutoAlign(bool enabled) {
    webViewController.evaluateJavascript(
        source: 'window.setScrollAutoAlign($enabled);');
  }

  void changeContinuousScroll(bool enabled) {
    webViewController.evaluateJavascript(
        source: 'changeStyle({continuousScroll: $enabled});');
  }

  void goToHref(String href) {
    unawaited(() async {
      final reflow = readingPageKey.currentState?.reflowReader;
      if (reflow != null) {
        final result = await webViewController.callAsyncJavaScript(
            functionBody: 'await window.goToHref(href); return true;',
            arguments: {'href': href});
        if (!mounted ||
            result?.error != null ||
            readingPageKey.currentState?.reflowReader != reflow) {
          return;
        }
        final info = await documentReflowInfo(null);
        if (mounted && readingPageKey.currentState?.reflowReader == reflow) {
          if (readingPageKey.currentState?.isComparingDocument == true) {
            await reflow.followOriginalPage((info['page'] as num).toInt());
          } else {
            await reflow.goToPage((info['page'] as num).toInt());
          }
        }
        return;
      }
      if (mounted) {
        await webViewController.evaluateJavascript(
            source: 'goToHref(${jsonEncode(href)})');
      }
    }());
  }

  Future<int?> chapterWordCount(String href) async {
    if (!mounted || !_readerReady || supportsDocumentImages || href.isEmpty) {
      return null;
    }
    try {
      final result = await webViewController.callAsyncJavaScript(
          functionBody: 'return await window.getChapterWordCount?.(href);',
          arguments: {'href': href});
      final count = result?.value;
      return count is num && count > 0 ? count.toInt() : null;
    } on Exception {
      // Closing the book or an unreadable section leaves the original label.
      return null;
    }
  }

  void turnPageFromKeyboard(int direction) {
    if (direction != 1 && direction != -1) return;
    if (readingPageKey.currentState?.isReflowActive == true) {
      unawaited(readingPageKey.currentState!.reflowReader?.turn(direction));
      return;
    }
    webViewController.evaluateJavascript(
        source: 'window.turnPageFromKeyboard($direction)');
  }

  void readerActionFromKeyboard(String action) {
    if (readingPageKey.currentState?.isReflowActive == true) {
      readingPageKey.currentState?.handleReaderShortcut(action);
      return;
    }
    webViewController.evaluateJavascript(
        source: 'window.readerActionFromKeyboard?.(${jsonEncode(action)})');
  }

  void panDocumentFromKeyboard(String key) {
    if (readingPageKey.currentState?.isReflowActive == true) return;
    unawaited(webViewController.evaluateJavascript(
        source: 'window.panDocumentFromKeyboard?.(${jsonEncode(key)})'));
  }

  String? _pendingLinkedCfi;

  void goToLinkedCfi(String cfi) {
    if (!_readerReady) {
      _pendingLinkedCfi = cfi;
      return;
    }
    goToCfi(cfi);
  }

  void goToCfi(String cfi) {
    final anchor = DocumentReflowAnchor.parse(cfi);
    if (anchor != null) {
      unawaited(readingPageKey.currentState?.openReflowAnchor(anchor));
      return;
    }
    if (cfi.startsWith(DocumentReflowAnchor.prefix)) return;
    readingPageKey.currentState?.activateOriginalDocumentPane();
    unawaited(() async {
      if (readingPageKey.currentState?.isReflowReading == true &&
          readingPageKey.currentState?.isComparingDocument != true) {
        await readingPageKey.currentState?.closeDocumentReflow();
      }
      if (mounted) {
        await webViewController.evaluateJavascript(
            source: 'goToCfi(${jsonEncode(cfi)});');
      }
    }());
  }

  Future<void> goToDocumentPage(int page) async {
    final current =
        await (isImageEpub ? epubImageInfo(null) : pdfRegionInfo(null));
    if (current['page'] == page) return;
    final result = await webViewController.callAsyncJavaScript(
        functionBody: 'return await window.goToDocumentOriginalPage(page);',
        arguments: {'page': page});
    if (result?.error != null || result?.value != true) {
      throw StateError('Original page navigation failed');
    }
  }

  bool _openingPositionRestored = false;
  bool _openingPluginsDispatched = false;
  bool _movedSinceOpening = false;

  /// Character offset of the live position in the open chapter, refreshed after
  /// every relocation. Cached because the mark badge is built on each frame and
  /// must not round-trip to the WebView while painting.
  ({String href, int offset})? _pluginPosition;
  int _pluginOffsetRequest = 0;
  Timer? _pluginOffsetTimer;
  Timer? _autoPluginTimer;
  PluginCancelToken? _autoPluginCancel;

  /// Height reserved for the mark row, so showing or hiding a label never
  /// reflows the header.
  static const double _pluginBadgeHeight = 16;

  /// Chapter the auto-run reader actions last ran for, so a page turn inside the
  /// same chapter does not spawn another worker.
  String _autoPluginsChapterHref = '';

  void _dispatchOpeningPlugins() {
    if (_openingPluginsDispatched ||
        !_openingPositionRestored ||
        !_pluginReadingPositionAvailable ||
        cfi.isEmpty ||
        (isPdfDocument &&
            (currentChapter < 1 || currentChapter > totalChapters))) {
      return;
    }
    _openingPluginsDispatched = true;
    if (_movedSinceOpening) return;
    final openingCfi = cfi;
    unawaited(runReaderOpenPlugins(
        book: book,
        isCurrent: () =>
            mounted &&
            _readerReady &&
            _isTopOfNavigationStack &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            !_hasNarrationSession &&
            !_movedSinceOpening &&
            readingPageKey.currentState?.isReflowReading != true,
        readingPosition: () async {
          final position = await pluginReadingPosition();
          if (position.position != openingCfi) {
            throw const PluginScriptFailure('stale');
          }
          return position;
        },
        applyReadingPosition: applyPluginReadingPosition));
  }

  bool get _pluginReadingPositionAvailable =>
      mounted &&
      _readerReady &&
      _readerPositionInitialized &&
      !_chapterLoading &&
      !_remotePositionPending &&
      widget.cfi == null &&
      readingPageKey.currentState?.isReflowReading != true &&
      !_hasNarrationSession;

  Future<PluginReadingPosition> pluginReadingPosition() async {
    if (!_pluginReadingPositionAvailable) {
      throw const PluginScriptFailure('unavailable');
    }
    await _progress.flush();
    final saved = await bookDao.readReadingPosition(book.id);
    if (!_pluginReadingPositionAvailable ||
        saved.deleted ||
        _progress.current?.revision != saved.revision) {
      throw const PluginScriptFailure('stale');
    }
    if (cfi.isEmpty ||
        !percentage.isFinite ||
        (isPdfDocument &&
            (currentChapter < 1 || currentChapter > totalChapters))) {
      throw const PluginScriptFailure('unavailable');
    }
    return PluginReadingPosition(
      position: cfi,
      percentage: isPdfDocument
          ? currentChapter / totalChapters
          : percentage.clamp(0.0, 1.0).toDouble(),
      revision: saved.revision,
      updatedAtMs: saved.position.isEmpty && saved.percentage == 0
          ? 0
          : saved.updatedAtMs,
      page: isPdfDocument ? currentChapter : null,
      pageCount: isPdfDocument ? totalChapters : null,
    );
  }

  Future<void> applyPluginReadingPosition(PluginReadingPosition expected,
      {required bool Function() isCurrent,
      int? page,
      String? cfi,
      double? percentage}) async {
    if (!isCurrent()) throw const PluginScriptFailure('cancelled');
    readingPageKey.currentState?.stopAutoScroll();
    await stopAutoScroll();
    final current = await pluginReadingPosition();
    if (!isCurrent() ||
        current.revision != expected.revision ||
        current.position != expected.position ||
        current.page != expected.page ||
        current.pageCount != expected.pageCount) {
      throw const PluginScriptFailure('stale');
    }
    final generation = _progress.generation;
    final narration = _progress.current?.narration;
    final result = await webViewController.callAsyncJavaScript(
      functionBody: '''
        const view = window.reader?.view;
        if (!view || view.renderer.isNavigating ||
            view.lastLocation?.cfi !== expected)
          return {stale: true};
        if (typeof target === "string") {
          const resolved = view.resolveNavigation(target);
          const section = view.book.sections[resolved?.index];
          if (!section?.createDocument) return null;
          const doc = await section.createDocument();
          if (resolved.anchor(doc) == null) return null;
          if (view.lastLocation?.cfi !== expected) return {stale: true};
        }
        if (!await window.restoreSyncedReadingPosition(target)) return null;
        await window.stopReaderAutoScroll("navigation");
        const location = view.lastLocation;
        if (!location || (typeof target === "number" &&
            location.section?.current !== target)) return null;
        return {cfi: location.cfi, fraction: location.fraction,
                region: location.pdfRegion};
      ''',
      arguments: {
        'expected': expected.position,
        'target': page != null ? page - 1 : cfi ?? {'fraction': percentage},
      },
    );
    final value = result?.value;
    if (value is Map && value['stale'] == true) {
      throw const PluginScriptFailure('stale');
    }
    final destination = value is Map ? value['cfi'] : null;
    final fraction = value is Map ? value['fraction'] : null;
    if (result?.error != null ||
        destination is! String ||
        destination.isEmpty ||
        fraction is! num ||
        !fraction.isFinite) {
      throw const PluginScriptFailure('unavailable');
    }
    final progress = fraction.clamp(0.0, 1.0).toDouble();
    final accepted = isCurrent() &&
        _pluginReadingPositionAvailable &&
        await _progress.record(destination, progress,
            generation: generation,
            expectedRevision: expected.revision,
            isCurrent: () => isCurrent() && _pluginReadingPositionAvailable,
            narration: narration?.canResume == true
                ? NarrationPosition(narration!.cfi, 'stopped')
                : null);
    if (!accepted) {
      if (mounted) {
        _remotePositionPending = true;
        await refreshReadingAfterSync();
      }
      throw const PluginScriptFailure('stale');
    }
    if (!mounted) return;
    widget.book.lastReadPosition = destination;
    widget.book.readingPercentage = progress;
    if (supportsDocumentImages && value is Map) {
      await PdfReadingStateStore(Prefs().prefs).savePosition(
          cssBookKey, destination, value['region'],
          enabled: pdfPanelReading);
    }
    ref.read(bookListProvider.notifier).refresh();
  }

  String get selectionChapterTitle =>
      readingPageKey.currentState?.isReflowActive == true
          ? readingPageKey.currentState!.reflowReader?.chapter ?? chapterTitle
          : chapterTitle;

  void clearReaderSelection() {
    if (readingPageKey.currentState?.isReflowActive == true) {
      readingPageKey.currentState?.reflowReader?.clearSelection();
    } else {
      webViewController.evaluateJavascript(source: 'clearSelection()');
    }
  }

  Future<void> addAnnotation(BookNote bookNote) async {
    if (bookNote.cfi.startsWith(DocumentReflowAnchor.prefix)) {
      await readingPageKey.currentState?.reflowReader?.refreshNotes();
      return;
    }
    // JSON also safely handles quotes, backslashes and multiline excerpts.
    final result = await webViewController.callAsyncJavaScript(
        functionBody:
            'await window.addAnnotation(${jsonEncode(bookNote.toJson())});');
    if (result?.error != null) {
      throw StateError('Annotation rendering failed: ${result!.error}');
    }
  }

  void addBookmarkHere({bool edit = false}) {
    webViewController.evaluateJavascript(source: 'addBookmarkHere($edit)');
  }

  Future<void> _deletePlainMark(int id, String cfi) async {
    try {
      final removed = await bookNoteDao.deletePlainMark(book.id, id, cfi);
      if (!mounted) return;
      if (removed) {
        await removeAnnotation(cfi);
        return;
      }
      await renderAnnotations(webViewController);
    } catch (error) {
      AnxLog.warning('Quick mark deletion failed: ${error.runtimeType}');
    }
    if (mounted) {
      AnxToast.show(ModuStrings.text(context, '删除失败，请单击标注后重试',
          'Could not delete. Tap the mark and try again.'));
    }
  }

  Future<void> removeAnnotation(String cfi, {bool bookmark = false}) async {
    if (cfi.startsWith(DocumentReflowAnchor.prefix)) {
      await readingPageKey.currentState?.reflowReader?.refreshNotes();
      return;
    }
    final result = await webViewController.callAsyncJavaScript(
        functionBody:
            'await window.removeAnnotation(${jsonEncode(cfi)}, $bookmark);');
    if (result?.error != null) {
      throw StateError('Annotation removal failed: ${result!.error}');
    }
  }

  void clearSearch() {
    ref.read(tocSearchProvider.notifier).clear();
    _clearSearchHighlights();
  }

  Future<void>? _searchNavigation;

  Future<void> navigateSearch(String target) async {
    if (_searchNavigation != null) return;
    final state = ref.read(tocSearchProvider);
    if (!state.isActive) return;
    final notifier = ref.read(tocSearchProvider.notifier);
    notifier.setNavigating(true);
    try {
      _searchNavigation = _goToSearchCfi(target);
      await _searchNavigation;
      if (mounted && ref.read(tocSearchProvider).requestId == state.requestId) {
        notifier.selectMatch(target);
      }
    } catch (_) {
      if (mounted) {
        AnxToast.show(ModuStrings.text(
            context, '无法跳转到搜索结果，请重试', 'Could not open this search result'));
      }
    } finally {
      _searchNavigation = null;
      if (mounted) {
        notifier.setNavigating(false);
      }
    }
  }

  Future<void> _goToSearchCfi(String target) async {
    readingPageKey.currentState?.activateOriginalDocumentPane();
    if (readingPageKey.currentState?.isComparingDocument != true) {
      await readingPageKey.currentState?.closeDocumentReflow();
    }
    final result = await webViewController.callAsyncJavaScript(
        functionBody:
            'return await window.goToSearchResult(${jsonEncode(target)})');
    if (result?.error != null || result?.value != true) {
      throw StateError('Search navigation failed');
    }
  }

  void moveSearch(int direction) {
    final state = ref.read(tocSearchProvider);
    final index = state.activeIndex + direction;
    final matches = state.matches;
    if (index >= 0 && index < matches.length) {
      unawaited(navigateSearch(matches[index].cfi));
    }
  }

  Future<void> closeBookSearch({bool returnToOrigin = false}) async {
    final origin = ref.read(tocSearchProvider).originCfi;
    final pending = _searchNavigation;
    clearSearch();
    try {
      await pending;
    } catch (_) {
      // A failed hit navigation must not prevent returning to the saved page.
      // navigateSearch already reports that navigation failure.
    }
    try {
      if (mounted && returnToOrigin && origin?.isNotEmpty == true) {
        await _goToSearchCfi(origin!);
      }
    } catch (_) {
      if (mounted) {
        AnxToast.show(ModuStrings.text(
            context, '无法返回原阅读位置', 'Could not return to the original position'));
      }
    }
  }

  void search(String text) {
    final sanitized = text.trim();
    if (sanitized.isEmpty) {
      clearSearch();
      return;
    }
    _clearSearchHighlights();
    ref.read(tocSearchProvider.notifier).start(sanitized, originCfi: cfi);
    final requestId = ref.read(tocSearchProvider).requestId;
    webViewController.evaluateJavascript(source: '''
      search(${jsonEncode(sanitized)}, {
        'requestId': $requestId,
        'scope': 'book',
        'matchCase': false,
        'matchDiacritics': false,
        'matchWholeWords': false,
      })
    ''');
  }

  void _clearSearchHighlights() {
    webViewController.evaluateJavascript(source: "clearSearch()");
  }

  Future<String> initTts(
      {String? fromCfi, bool preserveReadingPosition = false}) async {
    if (readingPageKey.currentState?.isReflowReading == true) return '';
    final settings = Prefs().ttsBufferSettings;
    _ttsMaxCharacters = settings.maxCharacters;
    _ttsSentenceMode = settings.sentenceMode;
    final result = await waitForTtsReader(
        'start',
        () => webViewController.callAsyncJavaScript(
              functionBody: _ttsModeScript +
                  (fromCfi != null && fromCfi.isNotEmpty
                      ? 'return await window.ttsFromCfi(${jsonEncode(fromCfi)}, $preserveReadingPosition)'
                      : 'return await window.ttsHere()'),
            ));
    if (result?.error != null) {
      throw StateError('TTS initialization failed: ${result!.error}');
    }
    return ttsTextResult(result?.value, error: result?.error);
  }

  Future<void> ttsStop() async {
    _ttsSentenceMode = null;
    if (readingPageKey.currentState?.isReflowReading == true) return;
    await webViewController.callAsyncJavaScript(
        functionBody: 'return ttsStop()');
  }

  Future<void> returnToTtsPosition() async {
    if (readingPageKey.currentState?.isReflowReading == true) return;
    final result = await webViewController.callAsyncJavaScript(
        functionBody: 'return await window.ttsReturnToPosition()');
    if (result?.error != null) {
      throw StateError('TTS position navigation failed: ${result!.error}');
    }
  }

  Future<void> setTtsBackground(bool background) async {
    try {
      await webViewController.evaluateJavascript(
          source: 'window.ttsSetBackground?.($background)');
    } catch (_) {
      // A lifecycle event may precede WebView creation or follow disposal.
    }
  }

  int _ttsMaxCharacters = 240;
  bool? _ttsSentenceMode;
  bool get ttsSentenceMode =>
      _ttsSentenceMode ?? Prefs().ttsBufferSettings.sentenceMode;
  String get _ttsModeScript =>
      'window.ttsSetParagraphMode(${getTtsService(Prefs().ttsService).isOnline}, $_ttsMaxCharacters, $ttsSentenceMode);\n';

  Future<String> _ttsTextCall(String function) async {
    if (readingPageKey.currentState?.isReflowReading == true) return '';
    final result = await waitForTtsReader(
        function,
        () => webViewController.callAsyncJavaScript(
            functionBody: '${_ttsModeScript}return await $function()'));
    if (result?.error != null) {
      throw StateError('TTS navigation failed: ${result!.error}');
    }
    return ttsTextResult(result?.value, error: result?.error);
  }

  Future<String> ttsNext() => _ttsTextCall('ttsNext');
  Future<String> ttsPrev() => _ttsTextCall('ttsPrev');
  Future<String> ttsPrevParagraph() => _ttsTextCall('ttsPrevParagraph');
  Future<String> ttsNextParagraph() => _ttsTextCall('ttsNextParagraph');
  Future<String> ttsPrevSection() => _ttsTextCall('ttsPrevSection');
  Future<String> ttsNextSection() => _ttsTextCall('ttsNextSection');

  Future<String> ttsPrepare() async {
    if (readingPageKey.currentState?.isReflowReading == true) return '';
    return await webViewController.evaluateJavascript(source: "ttsPrepare()");
  }

  TtsSentence? _parseTtsSentence(dynamic value) {
    if (value is Map<dynamic, dynamic>) {
      try {
        return TtsSentence.fromMap(value);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  List<TtsSentence> _parseTtsSentences(dynamic value) {
    if (value is! List) return const [];

    final sentences = <TtsSentence>[];
    for (final item in value) {
      final sentence = _parseTtsSentence(item);
      if (sentence != null) {
        sentences.add(sentence);
      }
    }
    return sentences;
  }

  Future<TtsSentence?> ttsCurrentDetail() async {
    final result = await webViewController.callAsyncJavaScript(
      functionBody: 'return ttsCurrentDetail()',
    );
    if (result?.error != null) {
      throw StateError('TTS cursor failed: ${result!.error}');
    }
    return _parseTtsSentence(result?.value);
  }

  Future<List<TtsSentence>> ttsCollectDetails({
    required int count,
    bool includeCurrent = false,
    int offset = 1,
  }) async {
    final result = await waitForTtsReader(
        'collect',
        () => webViewController.callAsyncJavaScript(
              functionBody:
                  'return ttsCollectDetails($count, ${includeCurrent ? 'true' : 'false'}, $offset)',
            ));
    if (result?.error != null) {
      throw StateError('TTS collection failed: ${result!.error}');
    }
    return _parseTtsSentences(result?.value);
  }

  Future<void> ttsHighlightByCfi(String cfi) async {
    await webViewController.callAsyncJavaScript(
      functionBody: 'return ttsHighlightByCfi(${jsonEncode(cfi)})',
    );
  }

  Future<void> ttsFollowProgress(
      {String? cfi, String? text, double? fraction, int? offset}) async {
    if (!mounted ||
        _narrationDetached ||
        _restoringNarration ||
        TtsHandler().mediaItem.value?.id != book.id.toString() ||
        !TtsHandler().isPlaying) {
      return;
    }
    try {
      await webViewController.evaluateJavascript(
          source: 'window.ttsFollowProgress?.(${jsonEncode({
            if (cfi != null) 'cfi': cfi,
            if (text != null) 'text': text,
            if (fraction != null) 'fraction': fraction,
            if (offset != null) 'offset': offset,
          })});');
    } catch (_) {
      // A hidden/disposed renderer must never interrupt cached audio.
    }
  }

  Future<bool> isFootNoteOpen() async => (await webViewController
      .evaluateJavascript(source: "window.isFootNoteOpen()"));

  void backHistory() {
    webViewController.evaluateJavascript(source: "back()");
  }

  void forwardHistory() {
    webViewController.evaluateJavascript(source: "forward()");
  }

  void closeHistory() {
    setState(() {
      showHistory = false;
      canGoBack = false;
      canGoForward = false;
    });
    // End this jump trail as well as hiding it. Ordinary reading/sync must not
    // bring a dismissed return capsule back; a new deliberate jump still can.
    webViewController.evaluateJavascript(source: 'clearNavigationHistory()');
  }

  void refreshToc() {
    webViewController.evaluateJavascript(source: "refreshToc()");
  }

  Future<String> theChapterContent() async =>
      await webViewController.evaluateJavascript(
        source: "theChapterContent()",
      );

  Future<String> previousContent(int count) async =>
      await webViewController.evaluateJavascript(
        source: "previousContent($count)",
      );

  Future<String> getCurrentChapterContent({int? maxCharacters}) async {
    if (!mounted) return '';
    final raw = maxCharacters != null && maxCharacters > 0
        ? await webViewController.evaluateJavascript(
            source: 'theChapterContent().trim().slice(0, $maxCharacters)',
          ) as String?
        : await theChapterContent();
    return _normalizeChapterContent(raw, maxCharacters);
  }

  /// Chapter text plus the live character offset, fetched in one round trip.
  Future<PluginChapterSegments> getChapterSegments({
    String? href,
    int from = 0,
    required int maxCharacters,
  }) async {
    if (!mounted || !book.filePath.toLowerCase().endsWith('.epub')) {
      throw const PluginScriptFailure('unavailable');
    }
    final result = await webViewController.callAsyncJavaScript(
      functionBody:
          'return await window.getChapterSegments({href, from, maxCharacters})',
      arguments: {'href': href, 'from': from, 'maxCharacters': maxCharacters},
    );
    final value = result?.value;
    if (value is! Map) throw const PluginScriptFailure('unavailable');
    final text = value['text'];
    if (text is! String) throw const PluginScriptFailure('unavailable');
    final offset = value['characterOffset'];
    final base = value['offsetBase'];
    return PluginChapterSegments(
      href: value['href'] as String? ?? '',
      text: text,
      characterOffset: offset is int ? offset : null,
      truncated: value['truncated'] == true,
      offsetBase: base is int ? base : 0,
    );
  }

  /// Character offset of the reading position inside the open chapter.
  Future<int?> locateCharacterOffset() async {
    if (!mounted || !book.filePath.toLowerCase().endsWith('.epub')) return null;
    final result = await webViewController.evaluateJavascript(
        source: 'window.getCharacterOffset()');
    return result is int ? result : null;
  }

  /// Flattened table of contents for the open book.
  Future<List<PluginTocEntry>> loadPluginToc() async {
    if (!mounted) return const [];
    final result = await webViewController.evaluateJavascript(
        source: 'JSON.stringify(window.getTocEntries())');
    if (result is! String || result.isEmpty) return const [];
    final decoded = jsonDecode(result);
    if (decoded is! List) return const [];
    final entries = <PluginTocEntry>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final href = raw['href'], title = raw['title'], depth = raw['depth'];
      if (href is! String || href.isEmpty) continue;
      entries.add(PluginTocEntry(
        href: href,
        title: title is String ? title : '',
        depth: depth is int ? depth : 1,
      ));
    }
    return entries;
  }

  Future<String> getChapterContentByHref(
    String href, {
    int? maxCharacters,
  }) async {
    if (!mounted || href.isEmpty) {
      return '';
    }

    final result = await webViewController.callAsyncJavaScript(
      functionBody: 'return await getChapterContentByHref(href, {maxChars})',
      arguments: {'href': href, 'maxChars': maxCharacters},
    );

    final value = result?.value;
    if (value is String) {
      return _normalizeChapterContent(value, maxCharacters);
    }
    return '';
  }

  String _normalizeChapterContent(String? content, int? maxCharacters) {
    if (content == null || content.isEmpty) {
      return '';
    }
    final trimmed = content.trim();
    if (maxCharacters != null &&
        maxCharacters > 0 &&
        trimmed.length > maxCharacters) {
      return trimmed.substring(0, maxCharacters);
    }
    return trimmed;
  }

  void _registerChapterContentBridge() {
    ref.read(chapterContentBridgeProvider.notifier).state =
        ChapterContentHandlers(
      fetchCurrentChapter: getCurrentChapterContent,
      fetchChapterByHref: getChapterContentByHref,
      fetchPreviousContent: ({int? maxCharacters}) async {
        final requestedCharacters = maxCharacters ?? 48000;
        final content = await previousContent(requestedCharacters);
        return _normalizeChapterContent(content, maxCharacters);
      },
    );
  }

  Future<void> _handleExternalLink(dynamic rawLink) async {
    String? normalizeExternalLink(dynamic raw) {
      if (raw == null) {
        return null;
      }
      if (raw is String && raw.trim().isNotEmpty) {
        return raw.trim();
      }
      if (raw is Map && raw['href'] is String) {
        final href = raw['href'].toString().trim();
        return href.isEmpty ? null : href;
      }
      return null;
    }

    final link = normalizeExternalLink(rawLink);
    if (!mounted || link == null) {
      return;
    }

    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme.isEmpty || uri.scheme == 'javascript') {
      AnxLog.warning('Ignored invalid external link: $link');
      return;
    }

    final shouldOpen = await showReaderDialog<bool>(
      animationStyle: AppMotion.style,
      context: context,
      builder: (dialogContext) {
        final l10n = L10n.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.readingPageOpenExternalLinkTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.readingPageOpenExternalLinkMessage),
              const SizedBox(height: 8),
              SelectableText(link),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.readingPageOpenExternalLinkAction),
            ),
          ],
        );
      },
    );

    if (shouldOpen != true) {
      return;
    }

    final opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      AnxLog.warning('Failed to open external link: $link');
    }
  }

  void onClick(Map<String, dynamic> location) {
    readingPageKey.currentState?.resetAwakeTimer();
    if (contextMenuEntry != null) {
      removeOverlay();
      return;
    }
    // Native WebView clicks do not automatically release a Flutter AI text
    // field. This callback runs after JS has excluded text-selection clicks.
    readingPageKey.currentState?.focusReaderFromTap();
    final x = location['x'];
    final y = location['y'];
    final part = coordinatesToPart(x, y);

    switch (readerTapAction(part,
        stylePrefs: stylePrefs,
        reverse: supportsDocumentImages && location['reverse'] == true)) {
      case PageTurningType.prev:
        prevPage();
        break;
      case PageTurningType.next:
        nextPage();
        break;
      case PageTurningType.menu:
        widget.showOrHideAppBarAndBottomBar(true);
        break;
      case PageTurningType.contents:
        if (_isTopOfNavigationStack) {
          unawaited(readingPageKey.currentState?.tocHandler());
        }
        break;
      case PageTurningType.none:
        break;
    }
  }

  Future<void> renderAnnotations(InAppWebViewController controller) async {
    List<BookNote> annotationList =
        await bookNoteDao.selectBookNotesByBookId(widget.book.id);
    await controller.callAsyncJavaScript(
        functionBody: 'await window.replaceReadingAnnotations('
            '${jsonEncode(annotationList.where((e) => !e.cfi.startsWith(DocumentReflowAnchor.prefix)).map((e) => e.toJson()).toList())});');
    await readingPageKey.currentState?.reflowReader?.refreshNotes();
  }

  Future<void> refreshReadingAfterSync({bool retryOnResume = false}) {
    if (!mounted || !_readerReady || widget.cfi != null) return Future.value();
    if (retryOnResume) {
      _syncRefreshRetry?.cancel();
      _syncRestoreAttempts = 0;
    }
    _refreshRequested = true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return Future.value();
    }
    return _syncRefresh ??= _refreshSyncedReader().whenComplete(() {
      _syncRefresh = null;
      if (_refreshRequested && mounted) unawaited(refreshReadingAfterSync());
    });
  }

  Future<void> _refreshSyncedReader() async {
    try {
      while (_refreshRequested && mounted) {
        _refreshRequested = false;
        // Compare against completed local writes, not a stale pre-flush snapshot.
        await _progress.flush();
        final previous = _progress.current;
        final latest = await _progress.refresh();
        final restorePosition = !supportsDocumentImages &&
                readingPageKey.currentState?.isReflowReading != true
            ? latest.resumePosition
            : latest.position;
        final preserveNarration = _hasActiveNarration &&
            !_remotePositionPending &&
            previous?.revision == latest.revision &&
            previous?.position == latest.position &&
            previous?.narration?.encode() == latest.narration?.encode();
        if (previous?.revision != latest.revision) _syncRestoreAttempts = 0;
        if (!mounted) return;
        if (latest.deleted) {
          _remotePositionPending = true;
          return;
        }
        if (preserveNarration) {
          _syncRefreshRetry?.cancel();
          _syncRestoreAttempts = 0;
          _remotePositionPending = false;
          _readerPositionInitialized = true;
          await renderAnnotations(webViewController);
          continue;
        }
        if (restorePosition.isNotEmpty &&
            (_remotePositionPending ||
                previous?.revision != latest.revision ||
                previous?.position != latest.position ||
                previous?.narration?.encode() != latest.narration?.encode() ||
                !_readerPositionInitialized)) {
          readingPageKey.currentState?.stopAutoScroll();
          _remotePositionPending = true;
          // Stop the old audio before moving the page. Its stop/progress callbacks
          // are suppressed until both remote cursors have been restored.
          if (_hasNarrationSession) await TtsHandler().stop();
          if (!mounted) return;
          final lifecycle = WidgetsBinding.instance.lifecycleState;
          if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
            return;
          }
          final result = await webViewController.callAsyncJavaScript(
              functionBody: 'return await window.restoreSyncedReadingPosition('
                  '${jsonEncode(restorePosition)}, ${!_readerPositionInitialized});');
          if (!mounted) return;
          if (result?.value != true) {
            _retrySyncedPosition();
            return;
          }
          // The relocation callback supplies the destination's percentage when
          // narration and the separately saved reading page differ.
          if (restorePosition == latest.position) {
            setState(() {
              percentage = latest.percentage;
            });
          }
          ref
              .read(currentReadingProvider.notifier)
              .update(percentage: percentage);
        }
        _readerPositionInitialized = true;
        widget.book.lastReadPosition = latest.position;
        widget.book.readingPercentage = latest.percentage;
        if (!supportsDocumentImages &&
            readingPageKey.currentState?.isReflowReading != true &&
            (_speechPosition?.encode() != latest.narration?.encode() ||
                (_remotePositionPending &&
                    latest.narration?.canResume == true))) {
          if (!await restoreNarration(latest.narration, replacePaused: true)) {
            _retrySyncedPosition();
            return;
          }
        }
        _remotePositionPending = false;
        _syncRestoreAttempts = 0;
        _syncRefreshRetry?.cancel();
        await renderAnnotations(webViewController);
      }
    } catch (error) {
      // No private CFI, note content or server data in diagnostics.
      AnxLog.warning('Reader sync refresh failed: ${error.runtimeType}');
      if (mounted && _remotePositionPending) _retrySyncedPosition();
    }
  }

  void _retrySyncedPosition() {
    _remotePositionPending = true;
    _syncRefreshRetry?.cancel();
    if (++_syncRestoreAttempts >= 3) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ModuStrings.text(context, "无法打开同步位置，请重新打开书籍。",
              "Reopen the book to restore the synced position."))));
      return;
    }
    _syncRefreshRetry = Timer(const Duration(milliseconds: 400), () {
      if (mounted) unawaited(refreshReadingAfterSync());
    });
  }

  bool _checkedOpeningProgress = false;
  bool _readerPositionInitialized = false;

  bool _restoringNarration = false;
  bool _narrationDetached = false;
  NarrationPosition? _speechPosition;

  void detachNarration() => _narrationDetached = true;

  bool get _hasNarrationSession {
    if (!mounted || _narrationDetached || supportsDocumentImages) return false;
    final handler = TtsHandler();
    return handler.tts.pageSource == null &&
        handler.mediaItem.value?.id == book.id.toString() &&
        handler.ttsStateNotifier.value != TtsStateEnum.stopped;
  }

  bool get _hasActiveNarration =>
      _hasNarrationSession &&
      const [TtsStateEnum.playing, TtsStateEnum.continued]
          .contains(TtsHandler().ttsStateNotifier.value);

  Future<bool> restoreNarration(NarrationPosition? saved,
      {bool replacePaused = false}) async {
    if (supportsDocumentImages ||
        !mounted ||
        _narrationDetached ||
        _restoringNarration ||
        (_hasNarrationSession && (!replacePaused || _hasActiveNarration)) ||
        widget.cfi != null ||
        readingPageKey.currentState?.isReflowReading == true) {
      return false;
    }
    _restoringNarration = true;
    try {
      if (_hasNarrationSession) {
        await TtsHandler().stop();
      } else {
        // Clearing a page highlight must not initialize an unconfigured engine.
        await ttsStop();
      }
      if (!mounted || _narrationDetached) return false;
      if (saved?.canResume == true &&
          !await TtsHandler().restorePaused(saved!.cfi)) {
        return false;
      }
      // With no paused/playing cursor, leave speech stopped and invisible.
      // The existing page anchor is the start point for the next explicit play.
      _speechPosition = saved?.canResume == true ? saved : null;
      return true;
    } catch (error) {
      AnxLog.warning('Narration restore failed: ${error.runtimeType}');
      return false;
    } finally {
      _restoringNarration = false;
    }
  }

  Future<void> recordNarrationState(TtsStateEnum state) async {
    // Reflow speech is session-local, not the original book's CFI cursor.
    if (supportsDocumentImages || TtsHandler().tts.pageSource != null) return;
    final current = _progress.current;
    final speech = _speechPosition;
    if (!mounted ||
        _narrationDetached ||
        _restoringNarration ||
        _remotePositionPending ||
        current == null ||
        speech == null ||
        TtsHandler().mediaItem.value?.id != book.id.toString()) {
      return;
    }
    if (!const [TtsStateEnum.playing, TtsStateEnum.paused, TtsStateEnum.stopped]
        .contains(state)) {
      return;
    }
    final next = NarrationPosition(speech.cfi, state.name);
    _speechPosition = next;
    try {
      final accepted = await _progress.recordNarration(next,
          generation: _progress.generation);
      if (!accepted && mounted) {
        _remotePositionPending = true;
        await refreshReadingAfterSync();
      }
    } catch (error) {
      AnxLog.warning('Narration save failed: ${error.runtimeType}');
    }
  }

  Future<void> _recordReadingAction(String position, double fraction,
      {dynamic pdfRegion, NarrationPosition? narration}) async {
    if (narration != null &&
        (supportsDocumentImages || TtsHandler().tts.pageSource != null)) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null &&
        lifecycle != AppLifecycleState.resumed &&
        !TtsHandler().isPlaying &&
        narration == null) {
      return;
    }
    if (!_readerReady ||
        _restoringNarration ||
        _narrationDetached ||
        !_readerPositionInitialized ||
        _remotePositionPending ||
        widget.cfi != null ||
        position.isEmpty) {
      return;
    }
    try {
      final accepted = await _progress.record(position, fraction,
          generation: _progress.generation, narration: narration);
      if (!mounted) return;
      if (!accepted) {
        _remotePositionPending = true;
        await refreshReadingAfterSync();
        return;
      }
      widget.book.lastReadPosition = position;
      widget.book.readingPercentage = fraction;
      if (supportsDocumentImages) {
        await PdfReadingStateStore(Prefs().prefs).savePosition(
            cssBookKey, position, pdfRegion,
            enabled: pdfPanelReading);
      }
      ref.read(bookListProvider.notifier).refresh();
    } catch (error) {
      AnxLog.warning('Reading action save failed: ${error.runtimeType}');
    }
  }

  void getThemeColor() {
    final theme = readingThemeForDisplay(stylePrefs,
        themes: widget.initialThemes, isDarkMode: isDarkMode);
    backgroundColor = theme.backgroundColor;
    textColor = theme.textColor;
  }

  void refreshReadingTheme() {
    if (!mounted) return;
    getThemeColor();
    changeTheme(ReadTheme(
      backgroundColor: backgroundColor!,
      textColor: textColor!,
      backgroundImagePath: '',
    ));
  }

  Future<void> setHandler(InAppWebViewController controller) async {
    controller.addJavaScriptHandler(
        handlerName: 'onReaderTextInteraction',
        callback: (args) async {
          if (!mounted ||
              !AnxPlatform.isIOS ||
              args.length != 1 ||
              args.first is! bool) {
            return;
          }
          // Reflowable iOS text uses reader handles; PDF and desktop stay native.
          final settings = await controller.getSettings() ?? initialSettings;
          if (!mounted) return;
          settings.isTextInteractionEnabled = args.first as bool;
          await controller.setSettings(settings: settings);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderWheelZoom',
        callback: (args) {
          if (args.length == 1 && (args.first == 1 || args.first == -1)) {
            zoomPdfFromWheel((args.first as num).toInt());
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderShortcut',
        callback: (args) {
          if (mounted && args.isNotEmpty && args.first is String) {
            readingPageKey.currentState?.handleReaderShortcut(args.first);
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onMangaPage',
        callback: (args) async {
          if (!mounted ||
              !_readerReady ||
              _mangaMode == 'off' ||
              args.length != 1 ||
              args.first is! Map) {
            return null;
          }
          final request = args.first as Map;
          final page =
              ReaderTranslationSession.bridgeGeneration(request['page']);
          final epoch = request['epoch'];
          if (page == null ||
              epoch != _mangaEpoch ||
              (_ocrPrecacheTotal != null && page >= _ocrPrecacheTotal!)) {
            return null;
          }
          _mangaRequest = page;
          try {
            return await _mangaReader.load(page,
                translationSettings: _mangaMode == 'translate'
                    ? fullTextTranslationIdentity()
                    : null);
          } catch (error) {
            if (mounted && _mangaEpoch == epoch && _mangaRequest == page) {
              AnxLog.warning('Manga page failed: ${error.runtimeType}');
              AnxToast.show(error is ReflowModelUnavailable
                  ? ModuStrings.text(context, '请先下载漫画识别模型。',
                      'Download the manga OCR model first.')
                  : ModuStrings.text(context, '本页处理失败，请在文字菜单中重新开启后重试。',
                      'Page processing failed. Toggle manga recognition to retry.'));
            }
            return null;
          } finally {
            _mangaRequest = null;
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'cancelMangaPage',
        callback: (args) {
          if (args.length == 1 &&
              args.first is Map &&
              args.first['epoch'] == _mangaEpoch &&
              args.first['page'] == _mangaRequest) {
            _mangaRequest = null;
            unawaited(_mangaReader.cancel());
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onPdfReadingSettings',
        callback: (_) async {
          if (!mounted) return null;
          documentReadingMode.value =
              DocumentReadingModeStore(Prefs().prefs).read(widget.book);
          // Text EPUB/TXT/other formats must never restore a stale image mode.
          if (!supportsDocumentImages) return {'mode': 'standard'};
          final store = PdfReadingStateStore(Prefs().prefs);
          final state = store.read(cssBookKey);
          final view = pdfReadingView;
          _comicInfoColor = comicInfoColor(view.theme);
          _updatePdfZoom(view.zoom);
          try {
            await readingPageKey.currentState
                ?.setDocumentRotation(view.screenRotation);
          } catch (error) {
            // A platform refusing orientation must not prevent opening the book.
            AnxLog.warning(
                'Reader rotation restore failed: ${error.runtimeType}');
          }
          return {
            ...state,
            'view': view.toJson(),
            'mode': documentReadingMode.value.storageValue,
            'enabled': pdfPanelReading,
            // Explicit note/link navigation must not restore an unrelated panel.
            if (widget.cfi != null) 'position': null,
            'layout':
                DocumentLayoutStore(Prefs().prefs).read(cssBookKey).toJson(),
          };
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderParagraphWords',
        callback: (args) {
          if (!mounted || !AnxPlatform.isAndroid || args.isEmpty) return null;
          return ReaderWordSelection.paragraphBounds(args.first);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderWordBounds',
        callback: (args) {
          if (!mounted || !AnxPlatform.isAndroid || args.isEmpty) return null;
          return ReaderWordSelection.bounds(args.first);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderChapterState',
        callback: (args) {
          if (!mounted || args.isEmpty || args.first is! Map) return;
          final data = args.first as Map;
          final duration = data['durationMs'];
          if (data['state'] == 'timing') {
            RuntimeDiagnostics.record(RuntimeEvent.reader,
                state: data['stage'] is String ? data['stage'] as String : null,
                durationMs:
                    duration is num && duration.isFinite && duration >= 0
                        ? duration.toInt()
                        : null);
            return;
          }
          RuntimeDiagnostics.record(RuntimeEvent.reader,
              state: data['state'] is String ? data['state'] as String : null,
              durationMs: duration is num && duration.isFinite && duration >= 0
                  ? duration.toInt()
                  : null);
          setState(() {
            _chapterLoading = data['state'] == 'loading';
            _chapterLoadFailed = data['state'] == 'failed';
            _chapterFontFailed = _chapterLoadFailed && data['reason'] == 'font';
            if (data['state'] == 'ready') _readerLoadFailed = false;
          });
          if (data['state'] == 'ready') _dispatchOpeningPlugins();
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderTap',
        callback: (_) =>
            readingPageKey.currentState?.consumeReaderToolbarTap() ?? false);
    controller.addJavaScriptHandler(
        handlerName: 'onAutoScrollStopped',
        callback: (args) {
          final data = args.isEmpty ? null : args.first;
          if (data is Map &&
              data['session'] is int &&
              readingPageKey.currentState?.isReflowActive != true) {
            readingPageKey.currentState
                ?.readerAutoScrollStopped(data['session'] as int);
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onReaderLoadError',
        callback: (_) => _showReaderLoadFailure());
    controller.addJavaScriptHandler(
        handlerName: 'onLoadEnd',
        callback: (args) async {
          if (!mounted) return;
          RuntimeDiagnostics.record(RuntimeEvent.reader, state: 'ready');
          setState(() {
            _readerReady = true;
            _readerLoadFailed = false;
          });
          if (!_checkedOpeningProgress &&
              widget.cfi == null &&
              Prefs().progressOnly &&
              Prefs().webdavStatus &&
              Prefs().autoSync) {
            _checkedOpeningProgress = true;
            // The revision listener applies the merged cursor without blocking rendering.
            unawaited(ref
                .read(syncProvider.notifier)
                .syncData(SyncDirection.both, null, immediate: true));
          }
          if (isPdfDocument) unawaited(_loadPdfNumbering());
          _configureEinkPreferences();
          _configureOcrPrecache();
          readingPageKey.currentState?.refreshDocumentReaderActivity();
          // Android can hide system bars while the chapter is still loading.
          // The Flutter frame already uses the new safe area; replay the DOM
          // gutters that could not be applied before the renderer was ready.
          if (_verticalInsetsPending) {
            _verticalInsetsPending = false;
            changeStyle(null);
          }
          await refreshReadingAfterSync();
          if (!mounted) return;
          await restoreNarration(_progress.current?.narration);
          if (!mounted) return;
          if (quickMarkEnabled) await setQuickMarkEnabled(true);
          // Opening/reloading a reader always requires a new explicit start.
          _translationSession.stop();
          _translationModes.update(TranslationModeEnum.off, isClassical: false);
          _classicalTranslator = null;
          _configureTranslationPrefetch();
          Prefs()
              .setBookTranslationMode(widget.book.id, TranslationModeEnum.off);
          if (!mounted) return;
          _openingPositionRestored = true;
          if (_pendingLinkedCfi != null) _openingPluginsDispatched = true;
          _dispatchOpeningPlugins();
          widget.onLoadEnd();
          final linkedCfi = _pendingLinkedCfi;
          _pendingLinkedCfi = null;
          if (linkedCfi != null) goToCfi(linkedCfi);
        });

    controller.addJavaScriptHandler(
        handlerName: 'onRelocated',
        callback: (args) {
          Map<String, dynamic> location = args[0];
          if (!mounted) return;
          if (_readerPositionInitialized && location['readingAction'] == true) {
            _movedSinceOpening = true;
          }
          _observeEinkPage(location);
          final region = location['pdfRegion'];
          if (supportsDocumentImages) {
            readingPageKey.currentState
                ?.originalDocumentPageChanged(documentOcrPage(location));
          }
          if (supportsDocumentImages &&
              (readingPageKey.currentState?.isReflowReading != true ||
                  readingPageKey.currentState?.isComparingDocument == true)) {
            _ocrPrecachePage = documentOcrPage(location);
            final total = location['totalChapters'];
            _ocrPrecacheTotal =
                total is num && total > 0 ? total.toInt() : null;
            _configureOcrPrecache();
          }
          if (supportsDocumentImages &&
              region is Map &&
              region['zoom'] is num) {
            final zoom = (region['zoom'] as num).toDouble();
            if (zoom.isFinite && zoom >= 1 && zoom <= 15) {
              _updatePdfZoom(zoom.clamp(1.0, 8.0));
            }
          }
          if (cfi == location['cfi'] &&
              writingMode.code == location['writingMode'] &&
              chapterCurrentPage == location['chapterCurrentPage'] &&
              chapterTotalPages == location['chapterTotalPages'] &&
              currentChapter == location['currentChapter'] &&
              totalChapters == location['totalChapters'] &&
              bookCurrentPage == location['bookCurrentPage'] &&
              bookTotalPages == location['bookTotalPages']) {
            if (location['readingAction'] == true) {
              unawaited(_recordReadingAction(cfi, percentage,
                  pdfRegion: location['pdfRegion']));
            }
            return;
          }
          // if (chapterHref != location['chapterHref']) {
          //   refreshToc();
          // }
          cfi = location['cfi'] ?? '';
          percentage =
              double.tryParse(location['percentage'].toString()) ?? 0.0;
          chapterTitle = location['chapterTitle'] ?? '';
          chapterHref = location['chapterHref'] ?? '';
          chapterCurrentPage = location['chapterCurrentPage'] ?? 0;
          chapterTotalPages = location['chapterTotalPages'] ?? 0;
          currentChapter = location['currentChapter'] ?? 0;
          totalChapters = location['totalChapters'] ?? 0;
          if (isPdfDocument) unawaited(_loadPdfNumbering());
          bookCurrentPage = location['bookCurrentPage'] ?? 0;
          bookTotalPages = location['bookTotalPages'] ?? 0;
          bookmarkExists = location['bookmark']['exists'] ?? false;
          bookmarkCfi = location['bookmark']['cfi'] ?? '';
          writingMode = WritingModeEnum.fromCode(location['writingMode'] ?? '');
          readingProgress.value = ReaderProgress(
            percentage: percentage,
            chapterTitle: chapterTitle,
            currentChapter: currentChapter,
            totalChapters: totalChapters,
            currentPage: chapterCurrentPage,
            totalPages: chapterTotalPages,
            chapters: readingProgress.value.chapters,
          );
          if (AnxPlatform.isMacOS) {
            // Only update labels. changeStyle here would repaginate and emit
            // another relocation on every page turn.
            controller.evaluateJavascript(
                source: 'window.updateVerticalPageChrome?.('
                    '${jsonEncode(_webVerticalChrome)})');
          }
          ref.read(currentReadingProvider.notifier).update(
                cfi: cfi,
                percentage: percentage,
                chapterTitle: chapterTitle,
                chapterHref: chapterHref,
                chapterCurrentPage: chapterCurrentPage,
                chapterTotalPages: chapterTotalPages,
              );
          widget.updateParent();
          _schedulePluginOffset(chapterHref);
          readingPageKey.currentState
              ?.onReminderPage(this, location['readingAction'] == true);
          _dispatchChapterPlugins(chapterHref);
          _dispatchOpeningPlugins();
          if (location['readingAction'] == true) {
            unawaited(_recordReadingAction(cfi, percentage,
                pdfRegion: location['pdfRegion']));
          }
          readingPageKey.currentState
              ?.resetAwakeTimer(autoScrollStopping: _autoScrollStop != null);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onTtsChapter',
        callback: (args) {
          if (!mounted || args.isEmpty || args.first is! Map) return;
          final title = (args.first as Map)['chapterTitle'];
          if (title is String) {
            TtsHandler().updateChapter(bookId: book.id, chapter: title);
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onTtsProgress',
        callback: (args) {
          if (supportsDocumentImages ||
              TtsHandler().tts.pageSource != null ||
              !mounted ||
              _narrationDetached ||
              _restoringNarration ||
              _remotePositionPending ||
              TtsHandler().mediaItem.value?.id != book.id.toString() ||
              TtsHandler().ttsStateNotifier.value == TtsStateEnum.stopped ||
              args.isEmpty ||
              args.first is! Map) {
            return;
          }
          final value = args.first as Map;
          final position = value['cfi'];
          final progress = value['percentage'];
          if (position is! String ||
              progress is! num ||
              !progress.isFinite ||
              progress < 0 ||
              progress > 1) {
            return;
          }
          if (!position.startsWith('epubcfi(')) return;
          final narration = NarrationPosition(
              position, TtsHandler().ttsStateNotifier.value.name);
          _speechPosition = narration;
          unawaited(_recordReadingAction(position, progress.toDouble(),
              narration: narration));
        });
    controller.addJavaScriptHandler(
        handlerName: 'onClick',
        callback: (args) {
          Map<String, dynamic> location = args[0];
          onClick(location);
        });
    controller.addJavaScriptHandler(
      handlerName: 'onExternalLink',
      callback: (args) async {
        final payload = args.isNotEmpty ? args.first : null;
        await _handleExternalLink(payload);
      },
    );
    controller.addJavaScriptHandler(
        handlerName: 'onSetToc',
        callback: (args) {
          if (!mounted || args.isEmpty || args.first is! List) return;
          final reading = ref.read(currentReadingProvider);
          if (!reading.isReading || reading.book?.id != book.id) return;
          final toc = (args.first as List)
              .whereType<Map>()
              .map((item) => TocItem.fromJson(Map<String, dynamic>.from(item)))
              .toList();
          ref.read(bookTocProvider.notifier).setToc(toc);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onSetProgressChapters',
        callback: (args) {
          if (!mounted || args.isEmpty || args.first is! List) return;
          final chapters = (args.first as List)
              .map((raw) => ReaderProgressChapter.fromJson(
                  Map<String, dynamic>.from(raw as Map)))
              .toList();
          readingProgress.value =
              readingProgress.value.copyWithChapters(chapters);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onQuickMark',
        callback: (args) async {
          if (!mounted ||
              !AnxPlatform.isMobile ||
              !quickMarkEnabled ||
              args.isEmpty ||
              args.first is! Map) {
            return null;
          }
          final data = args.first as Map;
          if (data['cfi'] is! String || data['text'] is! String) return null;
          try {
            final result = await _quickMarks.saveStroke(
                bookId: book.id,
                cfi: data['cfi'] as String,
                text: data['text'] as String,
                chapter: chapterTitle,
                color: Prefs().annotationColor,
                merge: data['merge'] is Map ? data['merge'] as Map : null);
            return result.toJson();
          } catch (_) {
            _quickMarkError();
            return null;
          }
        });
    controller.addJavaScriptHandler(
        handlerName: 'onCustomHighlightStatus',
        callback: (args) {
          if (!mounted || args.isEmpty) return;
          final messages = {
            'unsupported': ModuStrings.text(
                context,
                '当前阅读内核不支持正则高亮，请更新系统 WebView；普通 CSS 仍可使用。',
                'This web engine does not support regex highlights. Update WebView; layout CSS still works.'),
            'timeout': ModuStrings.text(context, '高亮规则匹配超时，已停止，请简化正则表达式。',
                'Highlight matching timed out. Please simplify the regex.'),
            'invalid': ModuStrings.text(context, '部分高亮正则有误，已跳过无效规则。',
                'Invalid highlight expressions were skipped.'),
            'limited': ModuStrings.text(context, '本章高亮达到安全上限，仅显示部分匹配。',
                'Chapter highlight limit reached; showing partial matches.'),
            'error': ModuStrings.text(context, '高亮规则暂时无法应用，正文阅读不受影响。',
                'Could not apply highlights; reading is unaffected.'),
          };
          final message = messages[args.first];
          if (message != null) AnxToast.show(message);
        });
    controller.addJavaScriptHandler(
        handlerName: 'onQuickMarkError',
        callback: (args) {
          if (AnxPlatform.isMobile) _quickMarkError();
        });
    controller.addJavaScriptHandler(
        handlerName: 'onSelectionEnd',
        callback: (args) {
          if (_selectionClearLocked) return;
          readingPageKey.currentState?.activateOriginalDocumentPane();
          Map<String, dynamic> location = args[0];
          if (AnxPlatform.isMobile &&
              quickMarkEnabled &&
              location['footnote'] != true) {
            return;
          }
          removeOverlay();
          String cfi = location['cfi'];
          String text = location['text'];
          bool footnote = location['footnote'];
          final rawContextText = location['contextText']?.toString();
          _lastSelectionContextText =
              (rawContextText?.trim().isEmpty ?? true) ? null : rawContextText;
          double left = (location['pos']['left'] as num).toDouble();
          double top = (location['pos']['top'] as num).toDouble();
          double right = (location['pos']['right'] as num).toDouble();
          double bottom = (location['pos']['bottom'] as num).toDouble();
          showContextMenu(
            context,
            left,
            top,
            right,
            bottom,
            text,
            cfi,
            null,
            footnote,
            writingMode.isVertical ? Axis.vertical : Axis.horizontal,
            contextText: _lastSelectionContextText,
            annotationIds: footnote
                ? const []
                : (location['annotationIds'] as List? ?? const [])
                    .whereType<int>()
                    .where((id) => id > 0)
                    .toSet()
                    .toList(),
          );
        });
    controller.addJavaScriptHandler(
        handlerName: 'onSelectionCleared',
        callback: (args) {
          if (readingPageKey.currentState?.isReflowActive == true) return;
          if (_selectionClearLocked) {
            _selectionClearPending = true;
            return;
          }
          _lastSelectionContextText = null;
          removeOverlay();
        });
    controller.addJavaScriptHandler(
        handlerName: 'onAnnotationClick',
        callback: (args) {
          if (_selectionClearLocked) return;
          Map<String, dynamic> annotation = args[0];
          if (annotation['quickMark'] == true &&
              (!AnxPlatform.isMobile ||
                  !quickMarkEnabled ||
                  !Prefs().quickMarkShowMenu)) {
            return;
          }
          removeOverlay();

          if (annotation['annotation'] == null) {
            if (supportsDocumentImages || TtsHandler().tts.pageSource != null) {
              return;
            }
            // Check if TTS is active and the click is on the currently read text
            final currentTtsState = TtsHandler().ttsStateNotifier.value;
            if (currentTtsState == TtsStateEnum.playing ||
                currentTtsState == TtsStateEnum.paused) {
              if (currentTtsState == TtsStateEnum.playing) {
                audioHandler.pause();
              } else {
                audioHandler.play();
              }
              return;
            }
          }

          int id = annotation['annotation']['id'];
          String cfi = annotation['annotation']['value'];
          if (annotation['quickDelete'] == true &&
              stylePrefs.doubleClickDeleteMark &&
              !quickMarkEnabled &&
              id > 0 &&
              cfi.isNotEmpty) {
            unawaited(_deletePlainMark(id, cfi));
            return;
          }
          String note = annotation['annotation']['note'];
          final rawContextText = annotation['contextText']?.toString();
          _lastSelectionContextText =
              (rawContextText?.trim().isEmpty ?? true) ? null : rawContextText;
          double left = (annotation['pos']['left'] as num).toDouble();
          double top = (annotation['pos']['top'] as num).toDouble();
          double right = (annotation['pos']['right'] as num).toDouble();
          double bottom = (annotation['pos']['bottom'] as num).toDouble();
          showContextMenu(
            context,
            left,
            top,
            right,
            bottom,
            note,
            cfi,
            id,
            false,
            writingMode.isVertical ? Axis.vertical : Axis.horizontal,
            contextText: _lastSelectionContextText,
          );
        });
    controller.addJavaScriptHandler(
      handlerName: 'onSearch',
      callback: (args) {
        Map<String, dynamic> search = args[0];
        final state = ref.read(tocSearchProvider);
        if (!state.isActive || search['requestId'] != state.requestId) {
          return null;
        }
        final tocSearch = ref.read(tocSearchProvider.notifier);
        if (search['error'] == true) {
          tocSearch.updateProgress(1);
          AnxToast.show(ModuStrings.text(
              context, '书内搜索失败，请重试', 'Book search failed; please retry'));
        } else if (search['process'] != null) {
          final progress = search['process'].toDouble();
          tocSearch.updateProgress(progress);
        } else {
          // Collect results without changing the reading position. Navigation
          // requires an explicit result tap or search-toolbar action.
          tocSearch.addResult(SearchResultModel.fromJson(search));
        }
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'renderAnnotations',
      callback: (args) {
        renderAnnotations(controller);
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'onPushState',
      callback: (args) {
        Map<String, dynamic> state = args[0];
        if (!mounted) return;
        setState(() {
          canGoBack = state['canGoBack'];
          canGoForward = state['canGoForward'];
          showHistory = canGoBack || canGoForward;
        });
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'onImageClick',
      callback: (args) async {
        if (!mounted || supportsDocumentImages) return;
        final payload = args[0];
        final image = payload is String ? payload : payload['image'] as String?;
        final token = payload is Map ? payload['token'] : null;
        if (image == null && token == null) return;
        final route = MaterialPageRoute<void>(
          builder: (context) => ImageViewer(
            image: image,
            bookName: widget.book.title,
            loadIndex: token == null
                ? null
                : () async {
                    final result = await controller.callAsyncJavaScript(
                      functionBody:
                          'return await window.bookImageGalleryIndex(token);',
                      arguments: {'token': token},
                    );
                    if (result == null || result.error != null) {
                      throw StateError('Image index unavailable');
                    }
                    return ImageGalleryIndex.fromBridge(result.value);
                  },
            locateImage: token == null
                ? null
                : (index) async {
                    final result = await controller.callAsyncJavaScript(
                      functionBody:
                          'return await window.goToBookImage(token, index);',
                      arguments: {'token': token, 'index': index},
                    );
                    return result?.error == null && result?.value == true;
                  },
            loadImage: (index) async {
              final result = await controller.callAsyncJavaScript(
                functionBody:
                    'return await window.bookImageGalleryImage(token, index);',
                arguments: {'token': token, 'index': index},
              );
              if (result?.error != null || result?.value is! String) {
                throw StateError('Book image unavailable');
              }
              return result!.value as String;
            },
          ),
        );
        try {
          await Navigator.of(context).push(route);
          await route.completed;
          if (mounted && AnxPlatform.isDesktop && _isTopOfNavigationStack) {
            readingPageKey.currentState?.focusReaderFromTap();
          }
        } finally {
          if (mounted && token != null) {
            await controller.callAsyncJavaScript(
              functionBody: 'window.closeBookImageGallery(token);',
              arguments: {'token': token},
            );
          }
        }
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'onFootnoteClose',
      callback: (args) {
        removeOverlay();
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'onPullUp',
      callback: (args) {
        widget.showOrHideAppBarAndBottomBar(true);
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'handleBookmark',
      callback: (args) async {
        Map<String, dynamic> detail = args[0]['detail'];
        bool remove = args[0]['remove'];
        String cfi = detail['cfi'] ?? '';
        double percentage = double.parse(detail['percentage'].toString());
        String content = detail['content'] as String? ?? '';
        final page = detail['page'];
        if (content.isEmpty && page is num) {
          final number = page.toInt() + 1;
          content = ModuStrings.text(context, '第 $number 页', 'Page $number');
        }

        if (remove) {
          await ref
              .read(bookmarkProvider(widget.book.id).notifier)
              .removeBookmark(
                cfi: cfi,
              );
          if (!mounted) return;
          ScaffoldMessenger.of(context).removeCurrentSnackBar();
          bookmarkCfi = '';
          bookmarkExists = false;
        } else {
          final bookmark = await ref
              .read(BookmarkProvider(widget.book.id).notifier)
              .addBookmark(
                BookmarkModel(
                  bookId: widget.book.id,
                  cfi: cfi,
                  percentage: percentage,
                  content: content,
                  chapter: chapterTitle,
                  updateTime: DateTime.now(),
                  createTime: DateTime.now(),
                ),
              );
          bookmarkCfi = cfi;
          bookmarkExists = true;
          if (!mounted) return;
          webViewController.evaluateJavascript(
              source: 'addAnnotation(${jsonEncode(bookmark.toJson())})');
          BookNotesList.bookmarkSaved(context, ref, book, bookmark,
              edit: args[0]['edit'] == true);
        }
        if (mounted) widget.updateParent();
      },
    );
    controller.addJavaScriptHandler(
      handlerName: 'translateText',
      callback: (args) async {
        final prefetchPages = args.length > 2
            ? ReaderTranslationSession.bridgeGeneration(args[2]) ?? 0
            : 0;
        final prefetch = prefetchPages > 0;
        try {
          if (!mounted || args.length < 2 || args[0] is! String) return null;
          if (prefetch &&
              prefetchPages != _requestedTranslationPrefetchPages()) {
            return null;
          }
          final generation = ReaderTranslationSession.bridgeGeneration(args[1]);
          if (generation == null) return null;
          final text = args[0] as String;
          final classical = _classicalTranslator;
          if (classical != null) {
            return await _translationSession.translate(
                generation, (runner) => classical.translate(text, runner),
                prefetch: prefetch);
          }
          return await _translateReaderText(
              text, _translationSession, generation,
              from: Prefs().fullTextTranslateFrom, prefetch: prefetch);
        } on TranslationCancelled {
          return null;
        } catch (e) {
          AnxLog.warning('Reader translation request failed: ${e.runtimeType}');
          if (!prefetch &&
              mounted &&
              _translationSession.enabled &&
              args.length > 1 &&
              args[1] == _translationSession.generation) {
            unawaited(
                setTranslationMode(TranslationModeEnum.off).catchError((_) {}));
            AnxToast.show(ModuStrings.text(context, '翻译失败，已停止。请检查翻译服务后重试。',
                'Translation failed and stopped. Check the service and try again.'));
          }
          return null;
        }
      },
    );
  }

  bool _brightnessWebViewReady = false;

  void _updateBookBrightness() {
    if (!mounted || !_brightnessWebViewReady) return;
    unawaited(webViewController
        .evaluateJavascript(
            source: AppBrightness.instance.readerDimmingScript())
        .catchError((_) => null));
  }

  Future<void> onWebViewCreated(InAppWebViewController controller,
      {Uri? pageCurlReaderUrl}) async {
    final navigation = _pageCurlNavigation;
    if (AnxPlatform.isAndroid) {
      await InAppWebViewController.setWebContentsDebuggingEnabled(
        kDebugMode,
      );
    }
    if (!mounted) return;
    webViewController = controller;
    _brightnessWebViewReady = true;
    _updateBookBrightness();
    setHandler(controller);
    _registerChapterContentBridge();
    if (pageCurlReaderUrl != null) {
      controller.addJavaScriptHandler(
          handlerName: 'capturePageCurl',
          callback: (JavaScriptHandlerFunctionData caller) => _capturePageCurl(
              controller, pageCurlReaderUrl, navigation, caller));
    }

    // Translation starts only from an explicit action in this reader session.
  }

  Future<void> Function(String)? markSelection;

  void removeOverlay() {
    if (markSelection != null) {
      markSelection = null;
      if (AnxPlatform.isAndroid) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            readingPageKey.currentState?.refreshDocumentReaderActivity();
          }
        });
      }
    }
    _selectionClearLocked = false;
    _selectionClearPending = false;
    if (contextMenuEntry == null || contextMenuEntry?.mounted == false) return;
    contextMenuEntry?.remove();
    contextMenuEntry = null;
  }

  Future<void> _handlePointerEvents(PointerEvent event) async {
    if (event is! PointerScrollEvent) return;
    final desktopPdf = AnxPlatform.isDesktop && isPdfDocument;
    final generation = _wheelInputGeneration;
    if (desktopPdf &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      _wheelInputGeneration++;
      _scrollDebounceTimer?.cancel();
      _accumulatedScrollDelta = 0;
      return;
    }
    // A zoom may cancel paging while the footnote query is still in flight.
    if ((!desktopPdf && await isFootNoteOpen()) ||
        generation != _wheelInputGeneration ||
        stylePrefs.pageTurnStyle == PageTurn.scroll) {
      return;
    }
    // Disable scroll wheel page turning when keyboard shortcuts are enabled
    if (stylePrefs.keyboardShortcutTurnPage) {
      return;
    }
    _accumulatedScrollDelta += event.scrollDelta.dy;
    _scrollDebounceTimer?.cancel();
    _scrollDebounceTimer = Timer(const Duration(milliseconds: 80), () {
      final delta = _accumulatedScrollDelta;
      _accumulatedScrollDelta = 0;
      if (!mounted || !delta.isFinite || delta.abs() < _scrollThreshold) return;
      if (desktopPdf) {
        if (!_readerReady ||
            !_isTopOfNavigationStack ||
            readingPageKey.currentState?.isReflowActive == true ||
            stylePrefs.keyboardShortcutTurnPage ||
            stylePrefs.pageTurnStyle == PageTurn.scroll) {
          return;
        }
        // WebView2 also forwards this wheel event to the PDF viewport. Check
        // its current fit, zoom and layout before allowing the queued turn.
        final direction = delta > 0 ? 1 : -1;
        unawaited(webViewController
            .evaluateJavascript(
                source: 'window.turnPdfPageFromWheel?.($direction); void 0;')
            .catchError((_) => null));
      } else if (delta > 0) {
        nextPage();
      } else {
        prevPage();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateBookBrightness();
    if (_readerReady) {
      final theme = readingThemeForDisplay(stylePrefs,
          themes: widget.initialThemes, isDarkMode: isDarkMode);
      if (backgroundColor != theme.backgroundColor ||
          textColor != theme.textColor) {
        refreshReadingTheme();
      }
    }
    // Keep the DOM gutters in sync with rotation/safe areas and UI text scaling.
    final insets = _verticalGeometry.toJson();
    if (!mapEquals(_lastVerticalInsets, insets)) {
      final hadInsets = _lastVerticalInsets != null;
      _lastVerticalInsets = insets;
      if (_readerReady) {
        changeStyle(null);
      } else if (hadInsets) {
        _verticalInsetsPending = true;
      }
    }
  }

  @override
  void initState() {
    RuntimeDiagnostics.record(RuntimeEvent.reader, state: 'create');
    if (widget.cfi?.startsWith(DocumentReflowAnchor.prefix) == true) {
      _pendingLinkedCfi = widget.cfi;
    }
    mangaSettings =
        DocumentReadingModeStore(Prefs().prefs).mangaSettings(widget.book);
    _progress = ReaderProgressSession(bookDao, widget.book.id);
    book = widget.book;
    // Opening a book rebinds the mark store: tables measured against another
    // book's offsets would land on the wrong paragraphs here.
    PluginReaderMarkStore.instance.bookId = book.id;
    PluginReaderMarkStore.instance.addListener(_onPluginMarksChanged);
    // Read import-time evidence immediately; menu selection must not depend on
    // the asynchronous WebView bridge or re-inspect the book on opening.
    documentReadingMode.value =
        DocumentReadingModeStore(Prefs().prefs).read(widget.book);
    AppBrightness.instance.addListener(_updateBookBrightness);
    Prefs().addListener(_configureEinkPreferences);
    Prefs().addListener(_configureOcrPrecache);
    Prefs().addListener(_configureTranslationTextStyle);
    Prefs().addListener(_configureTranslationPrefetch);
    getThemeColor();

    contextMenu = ContextMenu(
      settings: ContextMenuSettings(hideDefaultSystemContextMenuItems: true),
      onCreateContextMenu: (hitTestResult) async {
        if (!mounted || !_readerReady || !AnxPlatform.isAndroid) {
          return;
        }
        try {
          await webViewController.evaluateJavascript(
            source: 'window.onNativeReaderLongPress?.(); void 0;',
          );
        } catch (_) {
          // A chapter may have closed while Android created its selection menu.
        }
      },
      onHideContextMenu: () {
        // removeOverlay();
      },
    );
    super.initState();
  }

  Future<void> saveReadingProgress({bool captureVisiblePage = false}) async {
    // On exit, commit the last displayed page even if its relocation was a
    // passive reflow. Wake/timed sync must only drain writes, never stamp stale UI.
    final position = cfi;
    final generation = _progress.generation;
    final stopping = _autoScrollStop;
    final capture = captureVisiblePage &&
        _readerReady &&
        _readerPositionInitialized &&
        !_remotePositionPending &&
        !_restoringNarration &&
        !_narrationDetached &&
        !supportsDocumentImages &&
        readingPageKey.currentState?.isReflowReading != true &&
        widget.cfi == null &&
        position.isNotEmpty &&
        !_hasNarrationSession;
    if (capture) {
      await _progress.checkpointPage(position, percentage,
          generation: generation);
    }
    // Queue the exit checkpoint before detach; then drain the final scroll write.
    if (stopping != null) {
      await stopping;
      if (capture &&
          mounted &&
          !_narrationDetached &&
          !_remotePositionPending &&
          !_restoringNarration &&
          !_hasNarrationSession &&
          cfi != position) {
        await _progress.checkpointPage(cfi, percentage, generation: generation);
      }
    }
    await _progress.flush();
    await _quickMarks.flush();
  }

  void _showReaderLoadFailure() {
    if (!mounted || _readerReady || _readerLoadFailed) return;
    setState(() => _readerLoadFailed = true);
    AnxLog.warning('Reader initial load failed');
    RuntimeDiagnostics.record(RuntimeEvent.reader, state: 'failed');
  }

  Future<void> _retryReaderChapter() async {
    setState(() {
      _readerLoadFailed = false;
      _chapterLoadFailed = false;
      _chapterFontFailed = false;
    });
    if (_readerReady || _chapterLoading) {
      await webViewController.evaluateJavascript(
          source: 'window.retryReaderChapter?.()');
    } else {
      await webViewController.reload();
    }
  }

  @override
  void dispose() {
    RuntimeDiagnostics.record(RuntimeEvent.reader, state: 'dispose_pending');
    detachNarration();
    _brightnessWebViewReady = false;
    AppBrightness.instance.removeListener(_updateBookBrightness);
    Prefs().removeListener(_configureEinkPreferences);
    Prefs().removeListener(_configureOcrPrecache);
    Prefs().removeListener(_configureTranslationTextStyle);
    Prefs().removeListener(_configureTranslationPrefetch);
    _mangaEpoch++;
    unawaited(_mangaReader.cancel());
    _ocrPrecache.dispose();
    _einkPageRefresh.dispose();
    _translationSession.stop();
    documentReadingMode.dispose();
    pdfZoom.dispose();
    _translationModes.dispose();
    readingProgress.dispose();
    pdfNumbering.dispose();
    pdfAutomaticNumbering.dispose();
    _batteryLevel.dispose();
    _syncRefreshRetry?.cancel();
    _scrollDebounceTimer?.cancel();
    _pluginOffsetTimer?.cancel();
    _autoPluginTimer?.cancel();
    _autoPluginCancel?.cancel();
    PluginReaderMarkStore.instance.removeListener(_onPluginMarksChanged);
    // Marks belong to the open book; leaving it drops them so the next book
    // starts with nothing rather than a stale table from this one.
    PluginReaderMarkStore.instance.clear();
    unawaited(Sync().syncData(SyncDirection.both, null,
        immediate: true, savedReading: saveReadingProgress()));
    removeOverlay();
    super.dispose();
  }

  InAppWebViewSettings initialSettings = InAppWebViewSettings(
    supportZoom: false,
    transparentBackground: true,
    isInspectable: kDebugMode,
    // UIKit must not acquire a selection gesture before the reader loads.
    // The document bridge re-enables native interaction for fixed-layout books.
    isTextInteractionEnabled: !AnxPlatform.isIOS,
    // Prefer Flutter's texture-layer composition for reader/UI overlays.
    // initSurfaceAndroidView retains the engine's platform fallback. The build
    // override allows device diagnostics without altering user preferences.
    useHybridComposition: const bool.fromEnvironment(
        'MODU_READER_HYBRID_COMPOSITION',
        defaultValue: false),
  );

  bool get isDarkMode =>
      Theme.of(navigatorKey.currentContext!).brightness == Brightness.dark;

  void changeReadingInfo() {
    changeStyle(null);
  }

  Widget _buildHistoryCapsule() {
    final l10n = L10n.of(context);
    final buttonColor = Color(int.parse('0x$textColor')).withAlpha(200);

    // Common button style for all history navigation buttons
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size(0, 32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(32),
      ),
    );

    // Helper method to create history navigation buttons
    Widget createHistoryButton(
        IconData icon, String label, VoidCallback onPressed) {
      return TextButton.icon(
        icon: Icon(icon, size: 18, color: buttonColor),
        label: Text(label, style: TextStyle(color: buttonColor, fontSize: 14)),
        onPressed: onPressed,
        style: buttonStyle,
      );
    }

    // Build buttons list
    final List<Widget> buttons = [];

    if (canGoBack) {
      buttons.add(createHistoryButton(
        Icons.arrow_back,
        l10n.historyBack,
        backHistory,
      ));
    }

    buttons.add(createHistoryButton(
      Icons.close,
      l10n.historyClose,
      closeHistory,
    ));

    if (canGoForward) {
      buttons.add(createHistoryButton(
        Icons.arrow_forward,
        l10n.historyForward,
        forwardHistory,
      ));
    }
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 40),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
            child: Container(
              height: 32,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainer
                    .withAlpha(123),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outline,
                  width: 0.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: buttons,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget readingInfoWidget() {
    if (_verticalPage) {
      return AnxPlatform.isMacOS ? const SizedBox.shrink() : _verticalChrome;
    }
    final info = stylePrefs.readingInfo;
    return fontPreviewBuilder(
        _infoFont(info.header.font),
        (headerFamily) => fontPreviewBuilder(
            _infoFont(info.footer.font),
            (footerFamily) =>
                _horizontalReadingInfo(headerFamily, footerFamily)));
  }

  /// The plugin mark badge, or nothing at all when no plugin has a mark here.
  ///
  /// Kept height-free: an empty chapter returns a zero-size box, so a book that
  /// no plugin understands looks exactly as it did before installation.
  Widget _pluginMarkBadgeLine(TextStyle headerTextStyle) {
    final store = PluginReaderMarkStore.instance;
    final position = _pluginPosition;
    if (position == null ||
        position.href != chapterHref ||
        store.isEmpty ||
        store.bookId != book.id) {
      return const SizedBox.shrink();
    }
    // Look up by the chapter the reader is actually on, not by whichever table
    // happens to be first: a plugin may have published several chapters and
    // only one of them matches the text under the reader's eye.
    final href = chapterHref;
    if (href.isEmpty) return const SizedBox.shrink();
    final hit = store.badge(href: href, offset: position.offset);
    final label = hit == null
        ? ''
        : hit.mark.resolveLabel(
            Localizations.maybeLocaleOf(context)?.toLanguageTag());
    final style = hit?.table;
    // Fixed height whether or not this page carries a label: a row that comes
    // and goes made the header jump between one and two lines on every page
    // turn, which pulls the eye away from the text.
    final margins = stylePrefs.readingInfo.header;
    return SizedBox(
      height: _pluginBadgeHeight,
      child: Padding(
        padding: EdgeInsets.only(
          left: margins.leftMargin,
          right: margins.rightMargin,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 120),
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            child: label.isEmpty
                ? const SizedBox.shrink(key: ValueKey<String>('none'))
                : Text(
                    label,
                    key: ValueKey<String>(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: headerTextStyle.copyWith(
                      fontSize: style?.labelSize ?? 11,
                      color: headerTextStyle.color
                          ?.withValues(alpha: style?.labelAlpha ?? 0.85),
                      letterSpacing: 0.3,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// Recomputes the character offset after a relocation, debounced.
  ///
  /// Page turns land faster than a WebView round trip, so only the last one in a
  /// burst is measured. Without this the badge would trail the text.
  void _schedulePluginOffset(String href) {
    _pluginOffsetTimer?.cancel();
    final request = ++_pluginOffsetRequest;
    if (PluginReaderMarkStore.instance.isEmpty || href.isEmpty) {
      if (_pluginPosition != null) setState(() => _pluginPosition = null);
      return;
    }
    // Deliberately NOT cleared: nulling it on every page turn removed the
    // badge for one frame, which made the header jump between one and two
    // rows on each turn. The previous offset stays until the new one lands.
    _pluginOffsetTimer = Timer(const Duration(milliseconds: 60), () async {
      if (!mounted) return;
      final int? offset;
      try {
        offset = await locateCharacterOffset();
      } catch (_) {
        // A closed view or a chapter still laying out simply yields no badge.
        return;
      }
      if (!mounted || request != _pluginOffsetRequest || chapterHref != href) {
        return;
      }
      setState(() => _pluginPosition =
          offset == null ? null : (href: href, offset: offset));
    });
  }

  /// Runs the reader actions that opted into "run on every chapter change".
  ///
  /// This is what makes an automatic mark table possible: the plugin gets one
  /// invocation per chapter, so it can read that chapter and publish its ranges
  /// without the reader tapping anything. Only actions that declared an
  /// enabledSetting take part, and only while that toggle is on, so a package
  /// cannot quietly run code on every page turn.
  void _dispatchChapterPlugins(String href) {
    if (_autoPluginsChapterHref == href) return;
    _autoPluginsChapterHref = href;
    _autoPluginTimer?.cancel();
    _autoPluginCancel?.cancel();
    if (href.isEmpty ||
        !book.filePath.toLowerCase().endsWith('.epub') ||
        !PluginScriptActionRegistry.instance
            .forSurface(PluginScriptSurface.reader)
            .any((item) => item.action.enabledSetting != null)) {
      return;
    }
    final cancel = _autoPluginCancel = PluginCancelToken();
    // The relocation that announces a chapter change arrives while that
    // chapter is still loading, so _readerReady is still false. Running here
    // synchronously skipped the automatic path on every single chapter; wait
    // for the page to settle instead.
    bool current() => mounted && !cancel.isCancelled && chapterHref == href;
    _autoPluginTimer = Timer(const Duration(milliseconds: 900), () {
      if (!current()) return;
      unawaited(runReaderOpenPlugins(
        book: book,
        surface: PluginScriptSurface.reader,
        isCurrent: current,
        cancel: cancel,
        readingPosition: pluginReadingPosition,
        applyReadingPosition: applyPluginReadingPosition,
        segments: getChapterSegments,
        toc: loadPluginToc,
        locateCharacter: locateCharacterOffset,
        publishMarks: PluginReaderMarkStore.instance.publish,
        currentChapterHref: () => href,
      ));
    });
  }

  /// A plugin published marks while the reader sat still.
  ///
  /// The offset is otherwise only refreshed on a relocation, so publishing
  /// would leave it null and the badge would never appear until the next page
  /// turn — which reads as "nothing happened".
  void _onPluginMarksChanged() {
    if (!mounted) return;
    _schedulePluginOffset(chapterHref);
    setState(() {});
  }

  Widget _horizontalReadingInfo(String? headerFamily, String? footerFamily) {
    if (chapterCurrentPage == 0 && percentage == 0.0) {
      return const SizedBox();
    }

    final bodyColor = _comicInfoColor ?? Color(int.parse('0x$textColor'));

    Widget getWidget(ReadingInfoEnum readingInfoEnum, TextStyle textStyle) {
      final chapterTitleWidget = Text(
        chapterTitle.isEmpty ? widget.book.title : displayChapterTitle,
        style: textStyle,
      );

      final chapterProgressWidget = Text(
        currentPdfPageLabel ?? readingProgress.value.chapterProgress,
        style: textStyle,
      );
      final chapterPageProgressWidget = Text(
        currentPdfPageLabel ?? readingProgress.value.chapterPageProgress,
        style: textStyle,
      );

      final bookProgressWidget =
          Text('${(percentage * 100).toStringAsFixed(2)}%', style: textStyle);

      final timeWidget = MinuteClock(textStyle: textStyle);

      Widget batteryWidget() => ValueListenableBuilder<int?>(
          valueListenable: _batteryLevel,
          builder: (context, level, _) {
            if (level == null) return const SizedBox.shrink();
            return ReadingBatteryIndicator(
                level: level,
                color: textStyle.color ?? bodyColor,
                fontSize: textStyle.fontSize ?? 10,
                fontFamily: textStyle.fontFamily);
          });

      Widget batteryAndTimeWidget() => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              batteryWidget(),
              const SizedBox(width: 5),
              Flexible(child: timeWidget),
            ],
          );

      switch (readingInfoEnum) {
        case ReadingInfoEnum.chapterTitle:
          return chapterTitleWidget;
        case ReadingInfoEnum.chapterProgress:
          return chapterProgressWidget;
        case ReadingInfoEnum.chapterPageProgress:
          return chapterPageProgressWidget;
        case ReadingInfoEnum.bookProgress:
          return bookProgressWidget;
        case ReadingInfoEnum.bookPageProgress:
          return Text(
              currentPdfPageLabel ??
                  (bookTotalPages > 0
                      ? '${(bookCurrentPage + 1).clamp(1, bookTotalPages)}/$bookTotalPages'
                      : '—'),
              style: textStyle);
        case ReadingInfoEnum.battery:
          return batteryWidget();
        case ReadingInfoEnum.time:
          return timeWidget;
        case ReadingInfoEnum.batteryAndTime:
          return batteryAndTimeWidget();
        case ReadingInfoEnum.none:
          return const SizedBox(width: 30);
      }
    }

    final readingInfo = stylePrefs.readingInfo;

    final headerTextStyle = TextStyle(
      color: readingInfo.header.textColor(bodyColor),
      fontSize: readingInfo.header.fontSize,
      fontFamily:
          headerFamily ?? (readingInfo.header.font == 'system' ? '' : null),
      height: 1.2,
    );
    final footerTextStyle = TextStyle(
      color: readingInfo.footer.textColor(bodyColor),
      fontSize: readingInfo.footer.fontSize,
      fontFamily:
          footerFamily ?? (readingInfo.footer.font == 'system' ? '' : null),
      height: 1.2,
    );

    List<Widget> headerWidgets = [
      getWidget(readingInfo.header.left, headerTextStyle),
      getWidget(readingInfo.header.center, headerTextStyle),
      getWidget(readingInfo.header.right, headerTextStyle),
    ];

    List<Widget> footerWidgets = [
      getWidget(readingInfo.footer.left, footerTextStyle),
      getWidget(readingInfo.footer.center, footerTextStyle),
      getWidget(readingInfo.footer.right, footerTextStyle),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(
            top: readingInfo.header.verticalMargin,
            left: readingInfo.header.leftMargin,
            right: readingInfo.header.rightMargin,
          ),
          child: ReadingInfoLine(
            style: headerTextStyle,
            titleSlots: {
              for (final (index, field) in [
                readingInfo.header.left,
                readingInfo.header.center,
                readingInfo.header.right,
              ].indexed)
                if (field == ReadingInfoEnum.chapterTitle) index,
            },
            children: headerWidgets,
          ),
        ),
        // Second line of the header block. The row keeps a fixed height so a
        // label appearing or changing never shifts the chapter title above it.
        ListenableBuilder(
          listenable: PluginReaderMarkStore.instance,
          builder: (context, _) => _pluginMarkBadgeLine(headerTextStyle),
        ),
        const Spacer(),
        Padding(
          padding: EdgeInsets.only(
            bottom: readingInfo.footer.verticalMargin,
            left: readingInfo.footer.leftMargin,
            right: readingInfo.footer.rightMargin,
          ),
          child: ReadingInfoLine(
            style: footerTextStyle,
            titleSlots: {
              for (final (index, field) in [
                readingInfo.footer.left,
                readingInfo.footer.center,
                readingInfo.footer.right,
              ].indexed)
                if (field == ReadingInfoEnum.chapterTitle) index,
            },
            children: footerWidgets,
          ),
        ),
      ],
    );
  }

  Widget buildWebviewWithIOSWorkaround(
      BuildContext context, String url, String initialCfi) {
    final readerUrl = WebUri(generateUrl(
      url,
      _rendererRecoveryCfi ?? initialCfi,
      cssBookKey: cssBookKey,
      backgroundColor: backgroundColor,
      textColor: textColor,
      isDarkMode: Theme.of(context).brightness == Brightness.dark,
      verticalPageInsets: _verticalGeometry.toJson(),
      selectionSafeInsets: _selectionSafeInsets,
      verticalPageChrome: _webVerticalChrome,
    ));
    // Books with publisher scripts can reach parent APIs on some WebViews.
    // Only bind the capture bridge to the original script-disabled reader.
    final canBindPageCurl = !Prefs().enableJsForEpub &&
        (AnxPlatform.isAndroid ||
            AnxPlatform.isIOS ||
            AnxPlatform.isMacOS ||
            AnxPlatform.isWindows);
    final webView = RecoverableWebView(
      onGone: () {
        readingPageKey.currentState?.stopAutoScroll();
        _brightnessWebViewReady = false;
        _mangaEpoch++;
        _mangaMode = 'off';
        unawaited(_mangaReader.cancel());
        _rendererRecoveryCfi = _progress.current?.position;
        _readerReady = false;
        _chapterLoading = false;
        _readerLoadFailed = false;
        _chapterLoadFailed = false;
        _translationSession.stop();
        _translationPrefetchPages = 0;
        _scrollDebounceTimer?.cancel();
        if (_hasNarrationSession) unawaited(TtsHandler().pause());
        RuntimeDiagnostics.record(RuntimeEvent.reader, state: 'renderer_gone');
        setState(() {});
      },
      builder: (onGone) => InAppWebView(
        onRenderProcessGone: onGone,
        onWebContentProcessDidTerminate: (controller) =>
            onGone(controller, null),
        webViewEnvironment: webViewEnvironment,
        initialUrlRequest: URLRequest(url: readerUrl),
        initialSettings: initialSettings,
        contextMenu: contextMenu,
        onLoadStart: (_, __) => _pageCurlNavigation++,
        onLoadStop: (controller, uri) => onWebViewCreated(controller,
            pageCurlReaderUrl:
                canBindPageCurl && uri?.uriValue == readerUrl.uriValue
                    ? readerUrl.uriValue
                    : null),
        onReceivedError: (_, request, __) {
          if (request.isForMainFrame == true) _showReaderLoadFailure();
        },
        onReceivedHttpError: (_, request, __) {
          if (request.isForMainFrame == true) _showReaderLoadFailure();
        },
        onConsoleMessage: webviewConsoleMessage,
      ),
    );

    if (!AnxPlatform.isIOS) {
      return SizedBox.expand(child: webView);
    }

    return SizedBox.expand(
      child: Stack(
        children: [
          webView,
          Positioned.fill(
            child: PointerInterceptor(
              intercepting: !_isTopOfNavigationStack,
              debug: false,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(syncDatabaseRevisionProvider, (_, __) {
      unawaited(refreshReadingAfterSync());
    });
    String url = Server().bookUrl(File(widget.book.fileFullPath));
    String initialCfi =
        widget.cfi?.startsWith(DocumentReflowAnchor.prefix) == true
            ? widget.book.lastReadPosition
            : widget.cfi ?? widget.book.lastReadPosition;

    return Listener(
      onPointerSignal: _handlePointerEvents,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            buildWebviewWithIOSWorkaround(context, url, initialCfi),
            ValueListenableBuilder<ReaderProgress>(
              valueListenable: readingProgress,
              builder: (_, __, ___) => readingInfoWidget(),
            ),
            Consumer(builder: (context, ref, _) {
              final state = ref.watch(tocSearchProvider);
              if (!state.isActive) {
                return showHistory
                    ? _buildHistoryCapsule()
                    : const SizedBox.shrink();
              }
              return Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 38),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: PointerInterceptor(
                              child: SearchNavigationBar(
                            state: state,
                            onSearch: () =>
                                readingPageKey.currentState?.searchHandler(),
                            onPrevious: () => moveSearch(-1),
                            onNext: () => moveSearch(1),
                            onReturn: () => unawaited(
                                closeBookSearch(returnToOrigin: true)),
                            onClose: () => unawaited(closeBookSearch()),
                          )),
                        ),
                      )));
            }),
            if (_readerLoadFailed || _chapterLoadFailed)
              ReaderLoadingStatus(
                failed: _readerLoadFailed || _chapterLoadFailed,
                fontFailed: _chapterFontFailed,
                onRetry: _retryReaderChapter,
              ),
          ],
        ),
      ),
    );
  }
}
