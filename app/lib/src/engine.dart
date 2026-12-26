import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:ffi/ffi.dart';

@Native<Pointer<Void> Function(Pointer<Uint8>, Size)>(symbol: 'sm_open')
external Pointer<Void> _smOpen(Pointer<Uint8> bytes, int length);

@Native<Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>)>(symbol: 'sm_call')
external Pointer<Utf8> _smCall(Pointer<Void> engine, Pointer<Utf8> request);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'sm_free_text')
external void _smFreeText(Pointer<Utf8> text);

@Native<Void Function(Pointer<Void>)>(symbol: 'sm_close')
external void _smClose(Pointer<Void> engine);

/// Codes: too_far, no_path, not_walking, bad_request, crash.
class EngineException implements Exception {
  EngineException(this.code);
  final String code;
  @override
  String toString() => 'EngineException($code)';
}

enum Light { sun, tree, building, night }

/// Line pieces `[x1, y1, x2, y2, ...]` in metres, sorted by their light.
class LitLines {
  LitLines(Float32List lines, String letters) {
    for (final light in Light.values) {
      final letter = 'STBN'[light.index];
      final picked = <double>[];
      for (var i = 0; i < letters.length; i++) {
        if (letters[i] == letter) {
          picked.addAll(Float32List.sublistView(lines, i * 4, i * 4 + 4));
        }
      }
      byLight[light] = Float32List.fromList(picked);
    }
  }
  final byLight = <Light, Float32List>{};
}

class RouteStep {
  RouteStep(Map<String, dynamic> json)
    : name = json['name'] as String?,
      kind = json['kind'] as String,
      side = json['side'] as String,
      length = (json['length'] as num).toDouble();
  final String? name;
  final String kind;
  final String side;
  final double length;
}

class WalkRoute {
  WalkRoute(Map<String, dynamic> json)
    : length = _number(json, 'length'),
      seconds = _number(json, 'seconds'),
      sun = _number(json, 'sun'),
      tree = _number(json, 'tree'),
      building = _number(json, 'building'),
      longestSun = _number(json, 'longest_sun'),
      guessed = _number(json, 'guessed'),
      lines = _floats(json['lines']),
      steps = [
        for (final s in json['steps'] as List)
          RouteStep(s as Map<String, dynamic>),
      ],
      lit = LitLines(_floats(json['lines']), json['light'] as String);

  final double length, seconds, sun, tree, building, longestSun, guessed;
  final Float32List lines;
  final List<RouteStep> steps;
  final LitLines lit;

  double get shade => tree + building;

  /// The spot after walking some metres.
  Offset pointAt(double metres) {
    var left = metres;
    for (var i = 0; i + 3 < lines.length; i += 4) {
      final a = Offset(lines[i], lines[i + 1]);
      final b = Offset(lines[i + 2], lines[i + 3]);
      final length = (b - a).distance;
      if (left <= length) {
        return length == 0 ? a : a + (b - a) * (left / length);
      }
      left -= length;
    }
    return Offset(lines[lines.length - 2], lines[lines.length - 1]);
  }
}

class City {
  City(Map<String, dynamic> json)
    : name = json['name'] as String,
      attribution = json['attribution'] as String,
      _origin = _floats64(json['origin']),
      _scale = _floats64(json['metres_per_degree']),
      buildings = [
        for (final rings in json['buildings'] as List)
          [for (final ring in rings as List) _floats(ring)],
      ],
      trees = _floats(json['trees']),
      lines = _floats(json['lines']);

  final String name, attribution;
  final List<double> _origin, _scale;

  /// Rings of `[x, y, ...]`, the outer one first.
  final List<List<Float32List>> buildings;

  /// `[x, y, crown radius, ...]`
  final Float32List trees;

  /// Pavement pieces, in the order of [Engine.light].
  final Float32List lines;

  Offset fromGps(double latitude, double longitude) => Offset(
    (longitude - _origin[1]) * _scale[1],
    (latitude - _origin[0]) * _scale[0],
  );

  ({double latitude, double longitude}) toGps(Offset place) => (
    latitude: place.dy / _scale[0] + _origin[0],
    longitude: place.dx / _scale[1] + _origin[1],
  );

  late final Rect bounds = () {
    var box = Rect.fromLTWH(lines[0], lines[1], 0, 0);
    for (var i = 0; i + 1 < lines.length; i += 2) {
      final p = Offset(lines[i], lines[i + 1]);
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    return box;
  }();
}

class CityLight {
  CityLight(this.lit, this.sunElevation);
  final LitLines lit;
  final double sunElevation;
}

class Progress {
  Progress(Map<String, dynamic> json)
    : event = json['event'] as String,
      ahead = WalkRoute(json['ahead'] as Map<String, dynamic>);

  /// same, better_shade, strayed or arrived.
  final String event;
  final WalkRoute ahead;
}

double _number(Map<String, dynamic> json, String key) =>
    (json[key] as num).toDouble();

List<double> _floats64(dynamic list) => [
  for (final v in list as List) (v as num).toDouble(),
];

Float32List _floats(dynamic list) => Float32List.fromList(_floats64(list));

double _unix(DateTime t) => t.millisecondsSinceEpoch / 1000;

/// The Rust engine with one city loaded.
class Engine {
  Engine(Uint8List pack) {
    final bytes = malloc<Uint8>(pack.length);
    bytes.asTypedList(pack.length).setAll(0, pack);
    _engine = _smOpen(bytes, pack.length);
    malloc.free(bytes);
    if (_engine == nullptr) throw EngineException('bad_pack');
    city = City(_call({'cmd': 'city'}));
  }

  late final Pointer<Void> _engine;
  late final City city;

  void close() => _smClose(_engine);

  CityLight light(DateTime at) {
    final json = _call({'cmd': 'light', 'at': _unix(at)});
    return CityLight(
      LitLines(city.lines, json['light'] as String),
      _number(json, 'sun_elevation'),
    );
  }

  ({WalkRoute short, WalkRoute shady}) plan(
    Offset from,
    Offset to,
    DateTime at,
    double balance,
  ) {
    final json = _call({
      'cmd': 'plan',
      'from': [from.dx, from.dy],
      'to': [to.dx, to.dy],
      'at': _unix(at),
      'balance': balance,
    });
    return (
      short: WalkRoute(json['short'] as Map<String, dynamic>),
      shady: WalkRoute(json['shady'] as Map<String, dynamic>),
    );
  }

  Progress start(
    Offset from,
    Offset to,
    DateTime at,
    double balance, {
    required bool live,
  }) => Progress(
    _call({
      'cmd': 'start',
      'from': [from.dx, from.dy],
      'to': [to.dx, to.dy],
      'at': _unix(at),
      'balance': balance,
      'live': live,
    }),
  );

  Progress update(Offset here, DateTime at) => Progress(
    _call({
      'cmd': 'update',
      'here': [here.dx, here.dy],
      'at': _unix(at),
    }),
  );

  Progress adjust(DateTime at, double balance, {required bool live}) =>
      Progress(
        _call({
          'cmd': 'adjust',
          'at': _unix(at),
          'balance': balance,
          'live': live,
        }),
      );

  void stop() => _call({'cmd': 'stop'});

  Map<String, dynamic> _call(Map<String, Object> request) {
    final text = jsonEncode(request).toNativeUtf8();
    final answer = _smCall(_engine, text);
    malloc.free(text);
    if (answer == nullptr) throw EngineException('crash');
    final json = jsonDecode(answer.toDartString()) as Map<String, dynamic>;
    _smFreeText(answer);
    if (json['error'] case final String code) throw EngineException(code);
    return json;
  }
}
