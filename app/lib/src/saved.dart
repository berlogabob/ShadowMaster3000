import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'place_files.dart';
import 'places.dart';

/// Where the app keeps its few words between runs. Nothing leaves the phone.
abstract interface class Shelf {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class PhoneShelf implements Shelf {
  final _store = SharedPreferencesAsync();
  @override
  Future<String?> read(String key) => _store.getString(key);
  @override
  Future<void> write(String key, String value) => _store.setString(key, value);
}

/// Forgets everything in the end, for tests.
class MemoryShelf implements Shelf {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// The places the user saved, newest first.
class Favourites extends ChangeNotifier {
  Favourites(this._shelf);
  static const _key = 'favourites';
  final Shelf _shelf;

  List<Place> _all = const [];
  List<Place> get all => _all;

  Future<void> load() async {
    final text = await _shelf.read(_key);
    if (text == null) return;
    try {
      _all = readPlaces(Uint8List.fromList(utf8.encode(text)));
    } on FormatException {
      // Saving the next place would wipe it, so keep what is there.
      await _shelf.write('$_key.broken', text);
    }
  }

  Place? find(Place place) => _all.where(place.sameSpot).firstOrNull;

  void add(Place place, {int at = 0}) => _set([..._all]..insert(at, place));

  void replace(Place old, Place place) =>
      _set([for (final p in _all) identical(p, old) ? place : p]);

  /// Returns where it was, to be able to put it back.
  int remove(Place place) {
    final at = _all.indexOf(place);
    _set([..._all]..remove(place));
    return at;
  }

  /// Adds what is not there yet, and returns how many that were.
  int addAll(List<Place> places) {
    final known = {for (final p in _all) p.coordinates};
    final added = [
      for (final p in places)
        if (known.add(p.coordinates)) p,
    ];
    if (added.isNotEmpty) _set([..._all, ...added]);
    return added.length;
  }

  void _set(List<Place> all) {
    _all = List.unmodifiable(all);
    _shelf.write(_key, geoJson(_all));
    notifyListeners();
  }
}

enum Language { phone, russian, english }

class Settings extends ChangeNotifier {
  Settings(this._shelf);
  static const _key = 'settings';
  final Shelf _shelf;

  ThemeMode theme = ThemeMode.system;
  Language language = Language.phone;

  /// The first page was seen.
  bool welcomed = false;

  Future<void> load() async {
    final text = await _shelf.read(_key);
    if (text == null) return;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      theme = ThemeMode.values.asNameMap()[json['theme']] ?? theme;
      language = Language.values.asNameMap()[json['language']] ?? language;
      welcomed = json['welcomed'] == true;
    } on FormatException {
      // Start with the usual settings.
    }
  }

  void set({ThemeMode? theme, Language? language, bool? welcomed}) {
    this.theme = theme ?? this.theme;
    this.language = language ?? this.language;
    this.welcomed = welcomed ?? this.welcomed;
    _shelf.write(
      _key,
      jsonEncode({
        'theme': this.theme.name,
        'language': this.language.name,
        'welcomed': this.welcomed,
      }),
    );
    notifyListeners();
  }
}
