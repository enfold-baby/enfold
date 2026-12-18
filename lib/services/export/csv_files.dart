import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'care_csv.dart';

final csvFilesProvider = Provider((ref) => const CsvFiles());

/// The OS grants access only to the document the caregiver chooses.
/// Cancellation returns null without reading or writing a record.
class CsvFiles {
  const CsvFiles();
  static const _channel = MethodChannel('baby.enfold.app/csv');

  Future<Uint8List?> open() async {
    try {
      return await _channel.invokeMethod<Uint8List>('open', CareCsv.maxBytes);
    } on PlatformException catch (e) {
      if (e.code == 'too_large') throw CsvFailure.tooLarge;
      rethrow;
    }
  }

  Future<bool> save(String name, Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('save', {
        'name': name,
        'bytes': bytes,
      }) ??
      false;
}
