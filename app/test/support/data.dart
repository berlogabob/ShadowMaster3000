import 'dart:io';

import 'package:shadowmaster/src/app_data.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/file_dialogs.dart';
import 'package:shadowmaster/src/places.dart';
import 'package:shadowmaster/src/saved.dart';
import 'package:shadowmaster/src/walk.dart';

const packFile = 'assets/lisbon.smpk';

/// The app with the real city, on a July afternoon, nothing saved yet.
AppData testData(
  Engine engine, {
  bool welcomed = true,
  FileDialogs files = const FileDialogs(),
}) {
  final shelf = MemoryShelf();
  return AppData(
    walk: Walk(engine, clock: () => DateTime(2027, 7, 15, 16)),
    places: Places(File('assets/lisbon_places.json').readAsStringSync()),
    favourites: Favourites(shelf),
    settings: Settings(shelf)..welcomed = welcomed,
    mapBytes: File(packFile).lengthSync(),
    files: files,
  );
}
