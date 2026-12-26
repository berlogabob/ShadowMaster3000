import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// The phone's own windows to open and save a file.
class FileDialogs {
  const FileDialogs();

  /// Null if the user changed their mind.
  Future<Uint8List?> open() async =>
      // Phones do not know the type of map files, so any can be picked.
      (await FilePicker.pickFile())?.readAsBytes();

  /// False if the user changed their mind.
  Future<bool> save(String name, Uint8List bytes, String mimeType) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: mimeType,
      ) !=
      null;
}
