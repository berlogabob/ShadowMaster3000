import 'dart:math' as math;
import 'dart:ui';

import 'package:shadowmaster/src/city_map.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/walk.dart';

/// All maps are drawn this high around the same middle and cut to their size,
/// so that frames can share streets and houses.
const _drawn = Size(390, 640);

/// The map of the app as SVG paths in points from its middle, so that FigCraft
/// shows the same streets and routes. Colours are left to the tokens. Long
/// paths go to [layers], where equal ones are stored once.
Map<String, Object?> mapPaths(
  CityMapState map,
  Size size,
  List<String> layers,
) {
  final walk = map.widget.walk;
  final (:centre, :scale) = map.view;
  final frame = Rect.fromCenter(
    center: Offset.zero,
    width: _drawn.width,
    height: _drawn.height,
  );
  Offset screen(double x, double y) =>
      Offset((x - centre.dx) * scale, (centre.dy - y) * scale);
  int shared(String path) {
    final known = layers.indexOf(path);
    if (known >= 0) return known;
    layers.add(path);
    return layers.length - 1;
  }

  final houses = StringBuffer();
  for (final rings in walk.engine.city.buildings) {
    for (final ring in rings) {
      final points = _thin([
        for (var i = 0; i + 1 < ring.length; i += 2)
          screen(ring[i], ring[i + 1]),
      ]);
      if (points.length < 4 || _area(points).abs() < 5) continue;
      if (!_box(points).overlaps(frame)) continue;
      houses.write('M${points.map(_p).join('L')}Z');
    }
  }
  final trees = StringBuffer();
  final t = walk.engine.city.trees;
  for (var i = 0; i + 2 < t.length; i += 3) {
    final at = screen(t[i], t[i + 1]);
    final r = t[i + 2] * scale;
    if (r < 0.45 || !frame.inflate(r).contains(at)) continue;
    // Eight corners look round at this size, four do when it is tiny.
    final corners = r < 2 ? 4 : 8;
    final ring = [
      for (var k = 0; k < corners; k++)
        at + Offset.fromDirection(2 * math.pi * k / corners, r),
    ];
    trees.write('M${ring.map(_p).join('L')}Z');
  }
  Map<String, Object> lines(LitLines lit, {bool share = false}) => {
    for (final MapEntry(key: light, value: v) in lit.byLight.entries)
      if (_chains(v, screen, frame, least: share ? 1.5 : 0) case final path
          when path.isNotEmpty)
        light.name: share ? shared(path) : path,
  };
  List<num>? at(Offset? p) {
    if (p == null) return null;
    final s = screen(p.dx, p.dy);
    return [_n(s.dx), _n(s.dy)];
  }

  return {
    'size': [size.width, size.height],
    'street': _n(1.6 * scale),
    'houses': shared('$houses'),
    'trees': shared('$trees'),
    'streets': lines(walk.light.lit, share: true),
    if (walk.stage == Stage.planned) 'short': lines(walk.short!.lit),
    if (walk.shady case final r?) 'shady': lines(r.lit),
    'from': walk.here == null ? at(walk.from) : null,
    'to': at(walk.to),
    'here': at(walk.here),
    'saved': [for (final p in map.widget.saved) at(p)],
    'picked': at(map.widget.picked),
    'button': switch (walk.stage) {
      Stage.walking || Stage.arrived => null,
      _ => 'my_location',
    },
  };
}

num _n(double v) => (v * 10).round() / 10;
String _p(Offset p) => '${_n(p.dx)} ${_n(p.dy)}';

Rect _box(List<Offset> points) => points
    .map((p) => Rect.fromPoints(p, p))
    .reduce((a, b) => a.expandToInclude(b));

double _area(List<Offset> p) {
  var sum = 0.0;
  for (var i = 0; i + 1 < p.length; i++) {
    sum += p[i].dx * p[i + 1].dy - p[i + 1].dx * p[i].dy;
  }
  return sum / 2;
}

/// Drops points that no one can see at this size.
List<Offset> _thin(List<Offset> points) {
  final out = [points.first];
  for (final p in points.skip(1).take(math.max(0, points.length - 2))) {
    if ((p - out.last).distance >= 1.5) out.add(p);
  }
  if (points.length > 1) out.add(points.last);
  return out;
}

/// Joins pieces that continue each other, and leaves out what is off screen.
/// Streets shorter than [least] points are left out too.
String _chains(
  List<double> v,
  Offset Function(double, double) at,
  Rect frame, {
  required double least,
}) {
  final out = StringBuffer();
  var chain = <Offset>[];
  void flush() {
    if (chain.length > 1 &&
        _box(chain).longestSide >= least &&
        _box(chain).inflate(1).overlaps(frame)) {
      out.write('M${_thin(chain).map(_p).join('L')}');
    }
    chain = [];
  }

  for (var i = 0; i + 3 < v.length; i += 4) {
    final a = at(v[i], v[i + 1]);
    final b = at(v[i + 2], v[i + 3]);
    if (chain.isEmpty || (chain.last - a).distance > 0.05) {
      flush();
      chain.add(a);
    }
    chain.add(b);
  }
  flush();
  return '$out';
}
