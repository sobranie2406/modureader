import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:modu_reader/service/tts/tts_synthesis_error.dart';
import 'package:modu_reader/utils/log/common.dart';

const _bytesPerSecond = 24000 * 2;
const _headerSize = 44;

/// Only local loopback tests can use unencrypted connections.
bool isDeepSeekWebSocketUri(Uri? uri) {
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      (uri.scheme != 'wss' &&
          !(uri.scheme == 'ws' &&
              InternetAddress.tryParse(uri.host)?.isLoopback == true))) {
    return false;
  }
  return true;
}

/// https://api-docs.deepseek.com/zh-cn/guides/tts/
Future<Uint8List> synthesizeDeepSeekWebSocket({
  required String url,
  required String key,
  required String text,
  required String voice,
  required bool filterMarkdown,
  required Duration timeout,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !isDeepSeekWebSocketUri(uri)) {
    throw TtsSynthesisError(
        TtsFailureReason.configuration, 'DeepSeek WebSocket：请检查 wss:// 接口地址。');
  }
  final endpoint = uri.replace(queryParameters: {
    ...uri.queryParameters,
    'voice_id': voice,
    'format': 'pcm',
    'filter_markdown': filterMarkdown.toString(),
  });
  final timer = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = timeout;
  WebSocket? socket;
  final audio = BytesBuilder(copy: false)..add(Uint8List(_headerSize));
  var finish = 'missing';
  try {
    socket = await WebSocket.connect(endpoint.toString(),
            headers: {HttpHeaders.authorizationHeader: 'Bearer $key'},
            customClient: client)
        .timeout(timeout);
    socket.add(jsonEncode({'event': 'text', 'text': text}));
    socket.add('{"event":"finish_text"}');

    Future<Uint8List> receive() async {
      await for (final frame in socket!) {
        if (frame is List<int>) {
          if (audio.length + frame.length >
              _headerSize + _bytesPerSecond * 1800) {
            throw TtsSynthesisError(
                TtsFailureReason.invalidAudio, 'DeepSeek WebSocket：音频超过时长限制。');
          }
          audio.add(frame);
          continue;
        }
        final event = jsonDecode(frame as String);
        if (event is! Map || event['event'] != 'finish') continue;
        // Only known codes are safe to log. Server messages may echo input.
        finish = switch (event['code']) {
          'success' => 'success',
          'content_filter' => 'content_filter',
          'invalid_input' => 'invalid_input',
          'input_timeout' => 'input_timeout',
          'service_error' => 'service_error',
          _ => 'unknown',
        };
        if (finish != 'success') {
          final reason = switch (finish) {
            'content_filter' => TtsFailureReason.blocked,
            'invalid_input' => TtsFailureReason.configuration,
            'input_timeout' => TtsFailureReason.timeout,
            _ => TtsFailureReason.network,
          };
          throw TtsSynthesisError(reason, 'DeepSeek WebSocket：合成失败（$finish）。');
        }
        if (audio.length == _headerSize || audio.length.isOdd) {
          throw TtsSynthesisError(TtsFailureReason.invalidAudio,
              'DeepSeek WebSocket：没有返回完整的 PCM 音频。');
        }
        return _wave(audio.toBytes());
      }
      throw TtsSynthesisError(
          TtsFailureReason.truncated, 'DeepSeek WebSocket：连接提前结束，未确认合成完成。');
    }

    return await receive().timeout(timeout - timer.elapsed);
  } on TimeoutException {
    throw TtsSynthesisError(
        TtsFailureReason.timeout, 'DeepSeek WebSocket：合成超时。');
  } on FormatException {
    throw TtsSynthesisError(
        TtsFailureReason.invalidAudio, 'DeepSeek WebSocket：返回格式错误。');
  } on WebSocketException catch (e) {
    final status = e.httpStatusCode;
    if (status == null) {
      throw TtsSynthesisError(
          TtsFailureReason.network, 'DeepSeek WebSocket：连接中断。');
    }
    final hint = switch (status) {
      401 || 403 => '请检查 API Key',
      429 => '请求过多，请稍后重试',
      _ => '请检查 WebSocket 接口地址或稍后重试',
    };
    throw TtsSynthesisError(
        TtsFailureReason.http, 'DeepSeek WebSocket（$status）：$hint。',
        statusCode: status);
  } on Exception {
    throw TtsSynthesisError(TtsFailureReason.network,
        'DeepSeek WebSocket：连接失败，请检查网络、接口地址和 API Key。');
  } finally {
    socket?.close().ignore();
    client.close(force: true);
    AnxLog.info(
        'DeepSeek WebSocket finish=$finish elapsedMs=${timer.elapsedMilliseconds} '
        'audioMs=${(audio.length - _headerSize) * 1000 ~/ _bytesPerSecond}');
  }
}

// The first 44 bytes were reserved before collecting PCM frames. Write the
// final sizes once so the player never sees a streaming/unknown-length WAV.
Uint8List _wave(Uint8List bytes) {
  ByteData.sublistView(bytes)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, bytes.length - 8, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // fmt
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, 1, Endian.little) // mono
    ..setUint32(24, 24000, Endian.little)
    ..setUint32(28, _bytesPerSecond, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, bytes.length - _headerSize, Endian.little);
  return bytes;
}
