import 'dart:io';

import 'package:flutter/services.dart';

const maxRemoteBookBytes = 4 * 1024 * 1024 * 1024;

class InsufficientBookSpace implements Exception {
  const InsufficientBookSpace();
}

// Both assembling the ranges and importing the staged book need a second copy.
Future<void> checkBookSpace(Directory directory, int bytes) async {
  if (bytes <= 0) return;
  int? available;
  try {
    if (Platform.isAndroid) {
      available = await const MethodChannel('com.modu.reader/install_info')
          .invokeMethod<int>('availableBytes', directory.path);
    } else if (Platform.isLinux || Platform.isMacOS) {
      final result =
          await Process.run('/bin/df', ['-Pk', directory.absolute.path]);
      if (result.exitCode == 0) {
        final fields = result.stdout
            .toString()
            .trim()
            .split('\n')
            .last
            .split(RegExp(r'\s+'));
        if (fields.length >= 4) {
          final blocks = int.tryParse(fields[3]);
          if (blocks != null) available = blocks * 1024;
        }
      }
    }
  } on Exception {
    // Where the volume cannot be queried, the write still fails atomically.
    return;
  }
  if (available != null && available < bytes + (16 << 20)) {
    throw const InsufficientBookSpace();
  }
}
