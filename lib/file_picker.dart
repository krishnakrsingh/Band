// Dart side of the SAF file picker (native `com.h59.h59/filepick` channel).
// Returns the picked file's display name + bytes, or null when cancelled.
// Injectable for tests.
import 'package:flutter/services.dart';

class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

abstract class FilePickerApi {
  Future<PickedFile?> pick();
}

class MethodChannelFilePicker implements FilePickerApi {
  MethodChannelFilePicker([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.h59.h59/filepick');

  final MethodChannel _channel;

  @override
  Future<PickedFile?> pick() async {
    final res = await _channel.invokeMethod<dynamic>('pick');
    if (res is! Map) return null;
    final name = res['name'];
    final bytes = res['bytes'];
    if (name is! String || bytes is! Uint8List) return null;
    return PickedFile(name, bytes);
  }
}
