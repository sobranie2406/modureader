/// Per-book PDF colours. The default keeps the existing reader night switch.
enum PdfThemePreset {
  auto,
  original,
  sepia(0xfff1d4, 0x432f1c),
  green(0xdcebd7, 0x213b2a),
  gray(0xe5e6e7, 0x252627),
  dark(0x25272b, 0xd6d8db),
  black(0x000000, 0xffffff),
  custom,
  reverse(0x000000, 0xffffff),
  reader,
  modu,
  episteme;

  const PdfThemePreset([this.paper = 0xffffff, this.ink = 0x000000]);
  final int paper, ink;
}

enum PdfInversion { rgb, lightness, luma, symmetric }

/// A fixed palette is copied into the book, even if the original is later edited.
typedef PdfPalette = ({String id, bool dark, int paper, int ink});

class PdfPageTheme {
  const PdfPageTheme({
    this.preset = PdfThemePreset.auto,
    this.inversion = PdfInversion.rgb,
    this.palette,
    this.preserveImages = false,
    this.comicMode = false,
    this.customPaper = 0xfff8e8,
    this.customInk = 0x342e28,
  });

  final PdfThemePreset preset;
  final PdfInversion inversion;
  final PdfPalette? palette;
  final bool preserveImages;
  final bool comicMode;
  final int customPaper, customInk;

  int get paper =>
      palette?.paper ??
      (preset == PdfThemePreset.custom ? customPaper : preset.paper);
  int get ink =>
      palette?.ink ??
      (preset == PdfThemePreset.custom ? customInk : preset.ink);

  PdfPageTheme copyWith({
    PdfThemePreset? preset,
    PdfInversion? inversion,
    PdfPalette? palette,
    bool? preserveImages,
    bool? comicMode,
    int? customPaper,
    int? customInk,
  }) =>
      PdfPageTheme(
        preset: preset ?? this.preset,
        inversion: inversion ?? this.inversion,
        palette: palette ??
            (preset == null || preset == this.preset ? this.palette : null),
        preserveImages: preserveImages ?? this.preserveImages,
        comicMode: comicMode ?? this.comicMode,
        customPaper: customPaper ?? this.customPaper,
        customInk: customInk ?? this.customInk,
      );

  Map<String, dynamic> toJson() => {
        'preset': preset.name,
        'inversion': inversion.name,
        'preserveImages': preserveImages,
        if (comicMode) 'comicMode': true,
        if (palette case final selected?) ...{
          'paletteId': selected.id,
          'paletteDark': selected.dark,
        },
        'paper': paper,
        'ink': ink,
        if (preset != PdfThemePreset.custom) ...{
          'customPaper': customPaper,
          'customInk': customInk,
        },
      };

  factory PdfPageTheme.fromJson(dynamic json) {
    const defaults = PdfPageTheme();
    if (json is! Map) return defaults;
    int rgb(dynamic value, int fallback) =>
        value is int && value >= 0 && value <= 0xffffff ? value : fallback;
    final preset = PdfThemePreset.values.firstWhere(
        (v) => v.name == json['preset'],
        orElse: () => defaults.preset);
    final custom = preset == PdfThemePreset.custom;
    PdfPalette? palette;
    if (preset == PdfThemePreset.modu || preset == PdfThemePreset.episteme) {
      final id = json['paletteId'];
      final paper = rgb(json['paper'], -1);
      final ink = rgb(json['ink'], -1);
      if (id is! String || id.isEmpty || paper < 0 || ink < 0) return defaults;
      palette =
          (id: id, dark: json['paletteDark'] == true, paper: paper, ink: ink);
    }
    return PdfPageTheme(
      preset: preset,
      palette: palette,
      inversion: PdfInversion.values.firstWhere(
          (v) => v.name == json['inversion'],
          orElse: () => defaults.inversion),
      preserveImages: json['preserveImages'] == true,
      comicMode: json['comicMode'] == true,
      customPaper:
          rgb(json[custom ? 'paper' : 'customPaper'], defaults.customPaper),
      customInk: rgb(json[custom ? 'ink' : 'customInk'], defaults.customInk),
    );
  }
}
