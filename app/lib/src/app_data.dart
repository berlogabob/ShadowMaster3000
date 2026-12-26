import 'package:flutter/services.dart';

import 'engine.dart';
import 'file_dialogs.dart';
import 'places.dart';
import 'saved.dart';
import 'walk.dart';

/// Kept equal to pubspec.yaml by a test.
const appVersion = '0.1.0';

/// What all screens share.
class AppData {
  AppData({
    required this.walk,
    required this.places,
    required this.favourites,
    required this.settings,
    required this.mapBytes,
    this.files = const FileDialogs(),
  });

  static Future<AppData> load(Shelf shelf) async {
    final pack = await rootBundle.load('assets/lisbon.smpk');
    final data = AppData(
      walk: Walk(Engine(Uint8List.sublistView(pack))),
      places: Places(await rootBundle.loadString('assets/lisbon_places.json')),
      favourites: Favourites(shelf),
      settings: Settings(shelf),
      mapBytes: pack.lengthInBytes,
    );
    await Future.wait([data.favourites.load(), data.settings.load()]);
    return data;
  }

  final Walk walk;
  final Places places;
  final Favourites favourites;
  final Settings settings;
  final FileDialogs files;

  /// Size of the city on the phone.
  final int mapBytes;

  City get city => walk.engine.city;

  Offset onMap(Place place) => city.fromGps(place.latitude, place.longitude);

  /// Whether routes can start or end there.
  bool covers(Place place) => city.bounds.inflate(100).contains(onMap(place));
}
