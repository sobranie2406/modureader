import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'ocr_model_store.dart';
import 'ocr_models.dart';
import 'manga_ocr.dart';
import 'ocr_processing.dart';
import 'ocr_model_metadata.dart';
import 'document_text_geometry.dart';
import 'ohos_ocr_bridge.dart';

enum _OcrFailureStage {
  worker('ocr_worker_failed'),
  modelLoad('ocr_model_load_failed'),
  imageDecode('ocr_image_decode_failed'),
  imageProcessing('ocr_image_processing_failed'),
  inference('ocr_inference_failed'),
  cleanup('ocr_cleanup_failed');

  const _OcrFailureStage(this.reason);
  final String reason;
}

/// A recognition failure already recorded by [LocalOcrService].
class OcrFailure extends StateError {
  OcrFailure._(this._stage)
      : super('OCR failed or cancelled; select a smaller area and retry');

  final _OcrFailureStage _stage;
}

class OcrPageTimeout implements Exception {
  const OcrPageTimeout(this.limit);

  final Duration limit;
}

class OcrCancellation {
  bool cancelled = false;
  void Function()? _notify, _cancelPage;
  void cancel() {
    cancelled = true;
    _notify?.call();
    _cancelPage?.call();
  }

  void check() {
    if (cancelled) throw StateError('OCR cancelled');
  }

  Future<T> runPage<T>(
      Duration limit, Future<T> Function(OcrCancellation) process,
      {void Function()? cancelRender}) async {
    check();
    final page = OcrCancellation();
    final stopped = Completer<T>();
    _cancelPage = () {
      page.cancel();
      if (!stopped.isCompleted) {
        stopped.completeError(StateError('OCR cancelled'));
      }
    };
    try {
      return await Future.any(
              [stopped.future, Future<T>.sync(() => process(page))])
          .timeout(limit, onTimeout: () {
        // Let a native inference release its model lease before another can start.
        page.cancel();
        cancelRender?.call();
        AnxLog.warning(
            'OCR page exceeded ${limit.inSeconds}s; reason=ocr_timeout');
        throw OcrPageTimeout(limit);
      });
    } finally {
      _cancelPage = null;
    }
  }
}

class LocalOcrService {
  LocalOcrService({OhosOcrBridge? ohosBridge})
      : _ohos = ohosBridge ??
            (Platform.operatingSystem == 'ohos' ? const OhosOcrBridge() : null);

  static bool _running = false;
  final OhosOcrBridge? _ohos;

  /// Single on-demand job, no persistent queue, no restart/recovery task.
  Future<String> recognize(
          Uint8List image, OcrModelStore store, OcrCancellation cancellation,
          {bool vertical = false, void Function(int, int)? progress}) async =>
      (await recognizeWithRegions(image, store, cancellation,
              vertical: vertical, progress: progress))
          .text;

  Future<DocumentTextResult> recognizeWithRegions(
          Uint8List image, OcrModelStore store, OcrCancellation cancellation,
          {bool vertical = false, void Function(int, int)? progress}) =>
      store.withModelFiles(() => _recognize(image, store, cancellation,
          vertical: vertical, progress: progress));

  Future<DocumentTextResult> _recognize(
      Uint8List image, OcrModelStore store, OcrCancellation cancellation,
      {bool vertical = false, void Function(int, int)? progress}) async {
    if (_running) throw StateError('Another OCR task is running');
    _running = true;
    final port = ReceivePort();
    Isolate? worker;
    var ohosLoadStarted = false;
    Object? failure;
    try {
      cancellation.check();
      final Directory root;
      try {
        await store.verify();
        cancellation.check();
        root = await store.root();
      } catch (_) {
        cancellation.check();
        throw OcrFailure._(_OcrFailureStage.modelLoad);
      }
      cancellation.check();
      final ohos = _ohos;
      final token = ohos == null ? RootIsolateToken.instance : null;
      if (ohos == null && token == null) {
        throw OcrFailure._(_OcrFailureStage.worker);
      }
      cancellation.check();
      if (ohos != null) {
        // Keep the HarmonyOS channel on the root isolate. Image processing
        // and recognition decoding still run in the Dart worker.
        ohosLoadStarted = true;
        await ohos.load(root.path);
        cancellation.check();
      }
      worker = await Isolate.spawn(_ocrWorker,
          [port.sendPort, token, root.path, image, store.model.id, vertical],
          onError: port.sendPort, onExit: port.sendPort);
      await for (final event in port) {
        if (event is SendPort) {
          cancellation._notify = () => event.send('cancel');
          if (cancellation.cancelled) event.send('cancel');
        } else if (ohos != null &&
            event is List &&
            event.first == 'nativeRun') {
          cancellation.check();
          final output = await ohos.run(event[1] as String,
              event[2] as Float32List, (event[3] as List).cast<int>());
          cancellation.check();
          (event[4] as SendPort).send(output);
        } else if (event is List && event.first == 'progress') {
          progress?.call(event[1] as int, event[2] as int);
        } else if (event is List && event.first == 'result') {
          cancellation.check();
          return DocumentTextResult.decode(event[1] as Map);
        } else if (event case ['error', _OcrFailureStage stage]) {
          cancellation.check();
          throw OcrFailure._(stage);
        } else {
          cancellation.check();
          throw OcrFailure._(_OcrFailureStage.worker);
        }
      }
      throw OcrFailure._(_OcrFailureStage.worker);
    } catch (error, stack) {
      failure = error;
      if (error is OcrFailure && !cancellation.cancelled) {
        AnxLog.warning(
            'OCR recognition failed: StateError; reason=${error._stage.reason}',
            null,
            stack);
      }
      rethrow;
    } finally {
      cancellation._notify = null;
      port.close();
      worker?.kill();
      try {
        if (ohosLoadStarted) await _ohos!.close();
      } catch (_) {
        if (failure == null) rethrow;
      } finally {
        _running = false;
      }
    }
  }
}

@pragma('vm:entry-point')
void _ocrWorker(List<Object?> args) async {
  final reply = args[0] as SendPort;
  final token = args[1] as RootIsolateToken?;
  final onOhos = token == null;
  final commands = ReceivePort();
  var cancelled = false;
  commands.listen((_) => cancelled = true);
  final sessions = <String, OrtSession>{};
  const android = MethodChannel('com.modu.reader/local_ocr');
  var stage = _OcrFailureStage.worker;
  late List<Object?> result;
  try {
    if (!onOhos) BackgroundIsolateBinaryMessenger.ensureInitialized(token);
    reply.send(commands.sendPort);
    stage = _OcrFailureStage.modelLoad;
    final path = args[2] as String;
    final model = OcrModels.byId(args[4] as String);
    final manga = model == OcrModels.manga;
    final vertical = args[5] as bool;
    if (!onOhos && Platform.isAndroid && !manga) {
      await android.invokeMethod<void>('load', {'path': path});
    } else if (!onOhos) {
      for (final name
          in manga ? ['det', 'encoder', 'decoder'] : ['det', 'rec']) {
        if (cancelled) throw StateError('cancelled');
        sessions[name] = await OnnxRuntime().createSession('$path/$name.onnx',
            options: OrtSessionOptions(
                providers: const [OrtProvider.CPU],
                intraOpNumThreads: 2,
                interOpNumThreads: 1,
                useArena: false));
      }
    }
    Future<(List<double>, List<int>)> run(
        String name, Float32List values, List<int> shape) async {
      if (cancelled) throw StateError('cancelled');
      if (onOhos) {
        final answer = ReceivePort();
        try {
          reply.send(['nativeRun', name, values, shape, answer.sendPort]);
          final output = await answer.first as Map;
          final data = output['data'] as List;
          return (
            data is Float32List
                ? data
                : data
                    .map((v) => (v as num).toDouble())
                    .toList(growable: false),
            (output['shape'] as List).cast<int>()
          );
        } finally {
          answer.close();
        }
      }
      if (Platform.isAndroid) {
        final value = await android.invokeMapMethod<String, dynamic>(
            'run', {'name': name, 'data': values, 'shape': shape});
        return (
          (value!['data'] as List).map((v) => (v as num).toDouble()).toList(),
          (value['shape'] as List).cast<int>()
        );
      }
      final session = sessions[name]!;
      final input = await OrtValue.fromList(values, shape);
      Map<String, OrtValue> outputs = {};
      try {
        outputs = await session.run({session.inputNames.first: input});
        final out = outputs[session.outputNames.first]!;
        return (
          (await out.asFlattenedList())
              .map((v) => (v as num).toDouble())
              .toList(),
          out.shape
        );
      } finally {
        await input.dispose();
        for (final value in outputs.values) {
          await value.dispose();
        }
      }
    }

    late DocumentTextResult text;
    if (manga) {
      final vocab = await File('$path/vocab.txt').readAsLines();
      stage = _OcrFailureStage.imageDecode;
      final page = decodeOcrPage(args[3] as Uint8List);
      stage = _OcrFailureStage.inference;
      text = isUniformOcrPage(page)
          ? DocumentTextResult('')
          : await recognizeManga(page, vocab, sessions, () {
              if (cancelled) throw StateError('cancelled');
            }, (n, total) => reply.send(['progress', n, total]),
              vertical: vertical);
    } else {
      final alphabet = model.files.containsKey('rec.yml')
          ? ocrAlphabetFromConfig(await File('$path/rec.yml').readAsString())
          : ocrAlphabet(await File('$path/rec.onnx').readAsBytes());
      stage = _OcrFailureStage.imageDecode;
      text = await recognizeOcrImageWithRegions(
        args[3] as Uint8List,
        alphabet,
        (name, values, shape) async {
          stage = _OcrFailureStage.inference;
          final output = await run(name, values, shape);
          stage = _OcrFailureStage.imageProcessing;
          return output;
        },
        vertical: vertical,
        detectionThreshold: model.detectionThreshold,
        boxThreshold: model.boxThreshold,
        cancelled: () => cancelled,
        onImageDecoded: () => stage = _OcrFailureStage.imageProcessing,
        progress: (n, total) => reply.send(['progress', n, total]),
      );
    }
    result = ['result', text.toJson()];
  } catch (_) {
    // Native error messages can contain local paths. Send only the stage.
    result = ['error', stage];
  } finally {
    try {
      if (!onOhos && Platform.isAndroid && args[4] != OcrModels.manga.id) {
        await android.invokeMethod<void>('close');
      }
      for (final session in sessions.values) {
        await session.close();
      }
    } catch (_) {
      if (result.first == 'result') {
        result = ['error', _OcrFailureStage.cleanup];
      }
    }
    commands.close();
    reply.send(result);
  }
}
