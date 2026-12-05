import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'document_text_geometry.dart';

class OcrBox {
  const OcrBox(this.x, this.y, this.width, this.height);
  final int x, y, width, height;
}

/// PP-OCR mobile uses BGR, NCHW. Keep preprocessing out of the UI isolate.
Float32List ocrTensor(img.Image image,
    {required bool detection, int? paddedWidth, bool rgb = false}) {
  final w = paddedWidth ?? image.width, h = image.height;
  final data = Float32List(3 * w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      final channels = [rgb ? p.r : p.b, p.g, rgb ? p.b : p.r];
      for (var c = 0; c < 3; c++) {
        data[c * w * h + y * w + x] = detection
            ? (channels[c] / 255 - const [.485, .456, .406][c]) /
                const [.229, .224, .225][c]
            : channels[c] / 127.5 - 1;
      }
    }
  }
  return data;
}

/// Bounded DB probability components for upright printed lines. This is not a
/// semantic table/layout model. Users can crop one column before recognizing.
List<OcrBox> ocrBoxes(
    List<double> values, int w, int h, int originalW, int originalH,
    {double detectionThreshold = .3,
    double boxThreshold = .5,
    bool vertical = false}) {
  if (w <= 0 || h <= 0 || w * h > 1024 * 1024 || values.length != w * h) {
    throw const FormatException('Invalid detection map');
  }
  final seen = Uint8List(w * h), queue = Int32List(w * h), boxes = <OcrBox>[];
  for (var start = 0; start < values.length; start++) {
    if (seen[start] != 0 || values[start] < detectionThreshold) continue;
    var head = 0,
        tail = 1,
        left = start % w,
        right = left,
        top = start ~/ w,
        bottom = top;
    var score = 0.0;
    queue[0] = start;
    seen[start] = 1;
    while (head < tail) {
      final p = queue[head++], x = p % w, y = p ~/ w;
      score += values[p];
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx, yy = y + dy;
          if (xx < 0 || xx >= w || yy < 0 || yy >= h) continue;
          final n = yy * w + xx;
          if (seen[n] == 0 && values[n] >= detectionThreshold) {
            seen[n] = 1;
            queue[tail++] = n;
          }
        }
      }
    }
    if (tail < 6 ||
        score / tail < boxThreshold ||
        right - left < 2 ||
        bottom - top < 2) {
      continue;
    }
    final span = bottom - top + 1;
    final pad = (vertical ? math.min(right - left + 1, span) : span) * .55;
    final x = ((left - pad) * originalW / w).floor().clamp(0, originalW - 1);
    final y = ((top - pad) * originalH / h).floor().clamp(0, originalH - 1);
    final r =
        ((right + pad + 1) * originalW / w).ceil().clamp(x + 1, originalW);
    final b =
        ((bottom + pad + 1) * originalH / h).ceil().clamp(y + 1, originalH);
    boxes.add(OcrBox(x, y, r - x, b - y));
    if (boxes.length > 300) {
      throw const FormatException(
          'Too many text regions; select a smaller area');
    }
  }
  if (vertical) return orderVerticalOcrBoxes(boxes);
  // Stable row grouping rather than a non-transitive fuzzy sort comparator.
  boxes.sort((a, b) => a.y.compareTo(b.y));
  final ordered = <OcrBox>[];
  for (var i = 0; i < boxes.length;) {
    final first = boxes[i], row = <OcrBox>[first];
    i++;
    while (i < boxes.length &&
        boxes[i].y - first.y < math.min(first.height, boxes[i].height) * .4) {
      row.add(boxes[i++]);
    }
    row.sort((a, b) => a.x.compareTo(b.x));
    ordered.addAll(row);
  }
  return ordered;
}

List<OcrBox> orderVerticalOcrBoxes(List<OcrBox> boxes) {
  double center(OcrBox b) => b.x + b.width / 2;
  final sorted = [...boxes]..sort((a, b) => center(b).compareTo(center(a)));
  final result = <OcrBox>[];
  for (var i = 0; i < sorted.length;) {
    final first = sorted[i++];
    final column = [first];
    while (i < sorted.length &&
        center(first) - center(sorted[i]) <
            math.min(first.width, sorted[i].width) * .5) {
      column.add(sorted[i++]);
    }
    column.sort((a, b) => a.y.compareTo(b.y));
    result.addAll(column);
  }
  return result;
}

String decodeOcrCtc(List<double> data, List<int> shape, List<String> alphabet) {
  if (shape.length != 3 ||
      shape[0] != 1 ||
      shape[2] != alphabet.length ||
      data.length != shape[1] * shape[2]) {
    throw const FormatException('OCR vocabulary mismatch');
  }
  final out = StringBuffer();
  var previous = -1;
  for (var t = 0; t < shape[1]; t++) {
    var best = 0;
    for (var c = 1; c < shape[2]; c++) {
      if (data[t * shape[2] + c] > data[t * shape[2] + best]) best = c;
    }
    if (best != 0 && best != previous && data[t * shape[2] + best] >= .3) {
      out.write(alphabet[best]);
    }
    previous = best;
  }
  return out.toString().trim();
}

typedef OcrRun = Future<(List<double>, List<int>)> Function(
    String, Float32List, List<int>);

Future<String> recognizeOcrImage(
        Uint8List bytes, List<String> alphabet, OcrRun run,
        {required bool Function() cancelled,
        void Function(int, int)? progress}) async =>
    (await recognizeOcrImageWithRegions(bytes, alphabet, run,
            cancelled: cancelled, progress: progress))
        .text;

Future<DocumentTextResult> recognizeOcrImageWithRegions(
    Uint8List bytes, List<String> alphabet, OcrRun run,
    {required bool Function() cancelled,
    bool vertical = false,
    double detectionThreshold = .3,
    double boxThreshold = .5,
    void Function()? onImageDecoded,
    void Function(int, int)? progress}) async {
  void check() {
    if (cancelled()) throw StateError('OCR cancelled');
  }

  check();
  final image = decodeOcrPage(bytes);
  onImageDecoded?.call();
  if (isUniformOcrPage(image)) return DocumentTextResult('');
  final scale = math.min(1.0, 960 / math.max(image.width, image.height));
  final w = math.max(32, (image.width * scale / 32).round() * 32);
  final h = math.max(32, (image.height * scale / 32).round() * 32);
  final input = img.copyResize(image,
      width: w, height: h, interpolation: img.Interpolation.linear);
  final det = await run('det', ocrTensor(input, detection: true), [1, 3, h, w]);
  check();
  if (det.$2.length != 4 || det.$2[0] != 1 || det.$2[1] != 1) {
    throw const FormatException('Invalid OCR detector');
  }
  final boxes = ocrBoxes(
      det.$1, det.$2[3], det.$2[2], image.width, image.height,
      detectionThreshold: detectionThreshold,
      boxThreshold: boxThreshold,
      vertical: vertical);
  return recognizeOcrBoxes(image, boxes, (b) async {
    var crop =
        img.copyCrop(image, x: b.x, y: b.y, width: b.width, height: b.height);
    if (vertical && b.height >= b.width * 1.5) {
      crop = img.copyRotate(crop, angle: -90);
    }
    // v5 has a larger alphabet. Bound CTC output before allocating/bridging it.
    final maxWidth = math.min(1536, (5000000 ~/ alphabet.length) * 4);
    final width = (48 * crop.width / crop.height).ceil().clamp(8, maxWidth);
    final line = img.copyResize(crop,
        width: width, height: 48, interpolation: img.Interpolation.linear);
    final padded = math.max(320, width);
    final rec = await run(
        'rec',
        ocrTensor(line, detection: false, paddedWidth: padded),
        [1, 3, 48, padded]);
    check();
    return decodeOcrCtc(rec.$1, rec.$2, alphabet);
  }, check, progress);
}

// A plain white mask works on light paper. Leave dark or illustrated balloons
// untouched until tapped. Sample in source coordinates before scaling the page.
bool _lightBalloon(img.Image image, OcrBox box) {
  var light = 0;
  for (var row = 0; row < 7; row++) {
    for (var col = 0; col < 7; col++) {
      final p = image.getPixel(box.x + (2 * col + 1) * box.width ~/ 14,
          box.y + (2 * row + 1) * box.height ~/ 14);
      if (p.r >= 224 && p.g >= 224 && p.b >= 224) light++;
    }
  }
  return light >= 32;
}

Future<DocumentTextResult> recognizeOcrBoxes(
    img.Image image,
    List<OcrBox> boxes,
    Future<String> Function(OcrBox) recognize,
    void Function() check,
    void Function(int, int)? progress,
    {Map<OcrBox, OcrBox>? bubbles}) async {
  final lines = <String>[];
  final regions = <DocumentTextRegion>[];
  var offset = 0;
  for (var i = 0; i < boxes.length; i++) {
    check();
    final b = boxes[i];
    final text = await recognize(b);
    if (text.isNotEmpty) {
      if (lines.isNotEmpty) offset++;
      final bubble = bubbles?[b];
      regions.add(DocumentTextRegion(
          offset,
          offset + text.length,
          DocumentImageRect(b.x / image.width, b.y / image.height,
              b.width / image.width, b.height / image.height),
          tapToReveal: bubble != null && !_lightBalloon(image, bubble),
          bubble: bubble == null
              ? null
              : DocumentImageRect(
                  bubble.x / image.width,
                  bubble.y / image.height,
                  bubble.width / image.width,
                  bubble.height / image.height)));
      lines.add(text);
      offset += text.length;
    }
    progress?.call(i + 1, boxes.length);
    await Future<void>.delayed(Duration.zero);
  }
  check();
  return DocumentTextResult(lines.join('\n'), regions);
}

bool isUniformOcrPage(img.Image image) {
  final first = image.getPixel(0, 0);
  final r = first.r, g = first.g, b = first.b, a = first.a;
  for (final pixel in image) {
    if (pixel.r != r || pixel.g != g || pixel.b != b || pixel.a != a) {
      return false;
    }
  }
  return true;
}

img.Image decodeOcrPage(Uint8List bytes) {
  // Reject decompression bombs before allocating a decoded pixel buffer.
  final header = img.PngDecoder().startDecode(bytes);
  if (header == null ||
      header.width <= 0 ||
      header.height <= 0 ||
      header.width * header.height > 2097152) {
    throw const FormatException('Invalid OCR image dimensions');
  }
  final image = img.decodePng(bytes);
  if (image == null || image.width * image.height > 2097152) {
    throw const FormatException('Invalid OCR image');
  }
  return image;
}
