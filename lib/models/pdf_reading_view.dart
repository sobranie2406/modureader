import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/models/document_enhancement.dart';
import 'package:modu_reader/models/document_display_options.dart';

class PdfReadingView {
  const PdfReadingView(
      {this.zoom = 1,
      this.fit = 'screen',
      this.rotation = 0,
      this.screenRotation = 0,
      this.mode = 'single',
      this.theme = const PdfPageTheme(),
      this.display = const DocumentDisplayOptions(),
      this.enhancement = const DocumentEnhancement()});
  final DocumentEnhancement enhancement;
  final DocumentDisplayOptions display;
  final PdfPageTheme theme;
  final double zoom;
  final String fit;
  final int rotation;
  final int screenRotation;
  final String mode;

  factory PdfReadingView.fromJson(dynamic json,
      {bool legacyScreenRotation = false}) {
    if (json is! Map) throw const FormatException('Invalid PDF view');
    final zoom = json['zoom'];
    final fit = json['fit'];
    // Older Android and HarmonyOS views stored the screen angle in rotation.
    final legacy = legacyScreenRotation && !json.containsKey('screenRotation');
    final rotation = legacy ? 0 : json['rotation'];
    final screenRotation =
        legacy ? json['rotation'] : json['screenRotation'] ?? 0;
    final mode = json['mode'] ?? 'single';
    if (zoom is! num ||
        !zoom.isFinite ||
        zoom < 1 ||
        zoom > 15 ||
        !['screen', 'width'].contains(fit) ||
        rotation is! int ||
        ![0, 90, 180, 270].contains(rotation) ||
        screenRotation is! int ||
        ![0, 90, 180, 270].contains(screenRotation) ||
        !['single', 'spread', 'scroll'].contains(mode)) {
      throw const FormatException('Invalid PDF view');
    }
    return PdfReadingView(
        zoom: zoom.toDouble().clamp(1.0, 8.0),
        fit: fit,
        rotation: rotation,
        screenRotation: screenRotation,
        mode: mode,
        theme: PdfPageTheme.fromJson(json['theme']),
        display: DocumentDisplayOptions.fromJson(json['display']),
        enhancement: DocumentEnhancement.fromJson(json['enhancement']));
  }

  PdfReadingView copyWith(
          {double? zoom,
          String? fit,
          int? rotation,
          int? screenRotation,
          String? mode,
          PdfPageTheme? theme,
          DocumentDisplayOptions? display,
          DocumentEnhancement? enhancement}) =>
      PdfReadingView(
          zoom: zoom ?? this.zoom,
          fit: fit ?? this.fit,
          rotation: rotation ?? this.rotation,
          screenRotation: screenRotation ?? this.screenRotation,
          mode: mode ?? this.mode,
          theme: theme ?? this.theme,
          display: display ?? this.display,
          enhancement: enhancement ?? this.enhancement);

  Map<String, dynamic> toJson() => {
        'zoom': zoom,
        'fit': fit,
        'rotation': rotation,
        'screenRotation': screenRotation,
        'mode': mode,
        'display': display.toJson(),
        'theme': theme.toJson(),
        if (enhancement.enabled || enhancement.paperMode != 'preserve')
          'enhancement': enhancement.toJson()
      };
}
