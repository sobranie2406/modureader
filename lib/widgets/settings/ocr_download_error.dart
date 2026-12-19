import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:modu_reader/service/ocr/ocr_model_store.dart';
import 'package:modu_reader/utils/log/common.dart';

String ocrDownloadError(
    OcrModelStore store, Object error, String Function(String, String) t) {
  final file = store.failedFile;
  final status = error is DioException ? error.response?.statusCode : null;
  // Exception text can include signed URLs and local paths.
  final reason = error is DioException ? error.type.name : error.runtimeType;
  AnxLog.warning('OCR model download failed: model=${store.model.id} '
      'source=${store.downloadSource.name} file=$file error=$reason http=$status');

  final prefix = file == null ? '' : '$file · ';
  if (status != null) {
    return prefix +
        t('下载失败（HTTP $status），请稍后重试或切换下载源。',
            'Download failed (HTTP $status). Try later or switch sources.');
  }
  if (error is FileSystemException) {
    return prefix +
        t('无法保存模型，请检查可用存储空间后重试。',
            'Could not save the model. Check available storage and retry.');
  }
  if (error is FormatException) {
    return prefix +
        t('下载来源或文件未通过校验，请切换下载源或离线导入。',
            'Source or file verification failed. Switch sources or import offline.');
  }
  if (error is DioException ||
      error is HttpException ||
      error is SocketException ||
      error is TimeoutException) {
    return prefix +
        t('网络连接失败或下载中断，请切换下载源或离线导入。已校验的文件会保留。',
            'Connection failed or download interrupted. Switch sources or import offline. Verified files are kept.');
  }
  return prefix +
      t('下载失败，请重试或切换下载源。',
          'Download failed. Try again or change the download source.');
}
