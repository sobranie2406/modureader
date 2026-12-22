import 'dart:typed_data';

// Reject truncated chunks before caching. A null playback rate validates only.
Uint8List? checkedDeepSeekWave(Uint8List bytes, {double? androidPlaybackRate}) {
  final data = ByteData.sublistView(bytes);
  int uint32(int offset) => data.getUint32(offset, Endian.little);
  int uint16(int offset) => data.getUint16(offset, Endian.little);
  const riff = 0x52494646, wave = 0x57415645;
  const formatChunk = 0x666d7420, dataChunk = 0x64617461;
  if (bytes.length < 12 ||
      data.getUint32(0) != riff ||
      data.getUint32(8) != wave) {
    return null;
  }
  final size = uint32(4);
  // Streaming encoders may leave sizes unknown until the stream closes.
  final streaming = size == 0 || size == 0xffffffff;
  final end = streaming ? bytes.length : size + 8;
  if (end > bytes.length) return null;
  var frameSize = 0;
  var sampleRate = 0;
  var pcm16 = false;
  var sampleStart = 0;
  var sampleLength = 0;
  var dataChunks = 0;
  var offset = 12;
  while (offset < end) {
    if (offset + 8 > end) return null;
    final id = data.getUint32(offset);
    var length = uint32(offset + 4);
    offset += 8;
    if (id == dataChunk && streaming && (length == 0xffffffff || length == 0)) {
      length = end - offset;
    }
    if (length > end - offset) return null;
    if (id == formatChunk) {
      if (length < 16 || uint16(offset + 2) == 0 || uint32(offset + 4) == 0) {
        return null;
      }
      sampleRate = uint32(offset + 4);
      pcm16 = uint16(offset) == 1 && uint16(offset + 14) == 16;
      frameSize = uint16(offset + 12);
      if (frameSize == 0) return null;
      if (uint16(offset) == 1) {
        final bits = uint16(offset + 14);
        if (bits == 0 || frameSize != uint16(offset + 2) * ((bits + 7) ~/ 8)) {
          return null;
        }
      }
    } else if (id == dataChunk) {
      if (frameSize == 0 || length == 0 || length % frameSize != 0) {
        return null;
      }
      sampleStart = offset;
      sampleLength = length;
      dataChunks++;
    }
    offset += length + (length & 1);
  }
  if (dataChunks == 0) return null;
  if (androidPlaybackRate == null ||
      !androidPlaybackRate.isFinite ||
      !pcm16 ||
      dataChunks != 1 ||
      sampleRate > 96000 ||
      frameSize > 4 ||
      end != bytes.length) {
    return bytes;
  }

  // Android MediaPlayer may signal completion before the last samples reach
  // the speaker. Keep the guard inside the WAV, independent of paragraph pauses.
  final targetFrames =
      (sampleRate * 0.30 * androidPlaybackRate.clamp(0.1, 4.0)).round();
  final sampleEnd = sampleStart + sampleLength;
  var silentBytes = 0;
  final targetBytes = targetFrames * frameSize;
  while (silentBytes < sampleLength && silentBytes < targetBytes) {
    if (data.getInt16(sampleEnd - silentBytes - 2, Endian.little).abs() > 32) {
      break;
    }
    silentBytes += 2;
  }
  final extra = targetBytes - (silentBytes ~/ frameSize) * frameSize;
  if (extra == 0) return bytes;
  final padded = Uint8List(bytes.length + extra)
    ..setRange(0, sampleEnd, bytes)
    ..setRange(sampleEnd + extra, bytes.length + extra, bytes, sampleEnd);
  ByteData.sublistView(padded)
    ..setUint32(4, padded.length - 8, Endian.little)
    ..setUint32(sampleStart - 4, sampleLength + extra, Endian.little);
  return padded;
}
