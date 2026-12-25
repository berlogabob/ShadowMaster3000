import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'engine.dart';
import 'walk.dart';

const lightColours = {
  Light.sun: Color(0xFFF0A202),
  Light.tree: Color(0xFF4C9F50),
  Light.building: Color(0xFF3D5A80),
  Light.night: Color(0xFF6B7280),
};

/// Houses and trees, recorded once in squares so that only visible ones are
/// drawn.
class _Backdrop {
  _Backdrop(City city) {
    final houses = <(int, int), Path>{};
    for (final rings in city.buildings) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final ring in rings) {
        path.addPolygon([
          for (var i = 0; i + 1 < ring.length; i += 2)
            Offset(ring[i], ring[i + 1]),
        ], true);
      }
      final box = path.getBounds();
      final key = _key(box.center);
      _reach = math.max(_reach, box.longestSide / 2);
      (houses[key] ??= Path()).addPath(path, Offset.zero);
      houses[key]!.fillType = PathFillType.evenOdd;
    }
    final trees = <(int, int), Path>{};
    for (var i = 0; i + 2 < city.trees.length; i += 3) {
      final at = Offset(city.trees[i], city.trees[i + 1]);
      (trees[_key(at)] ??= Path()).addOval(
        Rect.fromCircle(center: at, radius: city.trees[i + 2]),
      );
    }
    final fill = Paint()..color = const Color(0xFFD5CFC4);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4
      ..color = const Color(0xFFBDB5A6);
    final green = Paint()..color = const Color(0xFFB9D8B0);
    for (final key in {...houses.keys, ...trees.keys}) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      if (houses[key] case final path?) {
        canvas
          ..drawPath(path, fill)
          ..drawPath(path, edge);
      }
      if (trees[key] case final path?) canvas.drawPath(path, green);
      _squares[key] = recorder.endRecording();
    }
  }

  static const _size = 200.0;
  final _squares = <(int, int), ui.Picture>{};
  double _reach = 0;

  static (int, int) _key(Offset p) =>
      ((p.dx / _size).floor(), (p.dy / _size).floor());

  void paint(Canvas canvas, Rect visible) {
    for (final MapEntry(key: (x, y), value: picture) in _squares.entries) {
      final square = Rect.fromLTWH(x * _size, y * _size, _size, _size);
      if (square.inflate(_reach).overlaps(visible)) canvas.drawPicture(picture);
    }
  }

  void dispose() {
    for (final p in _squares.values) {
      p.dispose();
    }
  }
}

/// The map: drag, pinch, tap to pick a place. Works without a network.
class CityMap extends StatefulWidget {
  const CityMap({super.key, required this.walk});
  final Walk walk;

  @override
  State<CityMap> createState() => _CityMapState();
}

class _CityMapState extends State<CityMap> {
  late final _backdrop = _Backdrop(widget.walk.engine.city);

  /// Place in the middle of the screen, in metres.
  late Offset _centre = widget.walk.engine.city.bounds.center;

  /// Screen points per metre.
  double _scale = 0;
  double _scaleBefore = 0;
  bool _follow = true;
  Stage? _stageBefore;

  @override
  void dispose() {
    _backdrop.dispose();
    super.dispose();
  }

  Offset _toPlace(Offset screen, Size size) {
    final d = (screen - size.center(Offset.zero)) / _scale;
    return _centre + Offset(d.dx, -d.dy);
  }

  void _zoom(double scale, Offset focus, Size size) {
    final before = _toPlace(focus, size);
    _scale = scale.clamp(0.15, 12.0);
    _centre += before - _toPlace(focus, size);
  }

  void _pan(Offset delta) {
    _follow = false;
    final box = widget.walk.engine.city.bounds;
    final moved = _centre - Offset(delta.dx, -delta.dy) / _scale;
    _centre = Offset(
      moved.dx.clamp(box.left, box.right),
      moved.dy.clamp(box.top, box.bottom),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final size = limits.biggest;
      final walk = widget.walk;
      if (_scale == 0) {
        _scale = size.longestSide / walk.engine.city.bounds.longestSide;
      }
      if (walk.stage == Stage.walking && _stageBefore != Stage.walking) {
        _follow = true;
        _scale = math.max(_scale, 1.6);
      }
      _stageBefore = walk.stage;
      if (_follow && walk.stage == Stage.walking) _centre = walk.here!;

      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            setState(
              () => _zoom(
                _scale * math.exp(-e.scrollDelta.dy / 300),
                e.localPosition,
                size,
              ),
            );
          }
        },
        child: GestureDetector(
          onTapUp: (d) => walk.tapMap(_toPlace(d.localPosition, size)),
          onScaleStart: (_) => _scaleBefore = _scale,
          onScaleUpdate: (d) => setState(() {
            _pan(d.focalPointDelta);
            if (d.pointerCount > 1) {
              _zoom(_scaleBefore * d.scale, d.localFocalPoint, size);
            }
          }),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _MapPainter(walk, _backdrop, _centre, _scale),
                ),
              ),
              if (walk.stage == Stage.walking && !_follow)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FloatingActionButton.small(
                    onPressed: () => setState(() => _follow = true),
                    child: const Icon(Icons.navigation),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.walk, this.backdrop, this.centre, this.scale)
    : light = walk.light,
      short = walk.stage == Stage.planned ? walk.short : null,
      shady = walk.shady,
      from = walk.from,
      to = walk.to,
      here = walk.here;

  final Walk walk;
  final _Backdrop backdrop;
  final Offset centre;
  final double scale;
  final CityLight light;
  final WalkRoute? short, shady;
  final Offset? from, to, here;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(const Color(0xFFF4F1EA), BlendMode.src);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale, -scale); // north is up
    canvas.translate(-centre.dx, -centre.dy);
    final visible = Rect.fromCenter(
      center: centre,
      width: size.width / scale,
      height: size.height / scale,
    );
    backdrop.paint(canvas, visible);

    final routeShown = shady != null;
    _lines(canvas, light.lit, 1.6, routeShown ? 0.4 : 1);
    // Route widths stay the same on the screen at any zoom.
    if (short case final r?) {
      _halo(canvas, r.lines, 7 / scale);
      _lines(canvas, r.lit, 4 / scale, 1);
    }
    if (shady case final r?) {
      _halo(canvas, r.lines, 11 / scale);
      _lines(canvas, r.lit, 8 / scale, 1);
    }
    canvas.restore();

    Offset screen(Offset p) {
      final d = (p - centre) * scale;
      return size.center(Offset(d.dx, -d.dy));
    }

    if (from case final p? when here == null) _pin(canvas, screen(p), 'A');
    if (to case final p?) _pin(canvas, screen(p), 'B');
    if (here case final p?) {
      canvas
        ..drawCircle(screen(p), 12, Paint()..color = Colors.white)
        ..drawCircle(screen(p), 9, Paint()..color = const Color(0xFFD62246));
    }
  }

  void _lines(Canvas canvas, LitLines lit, double width, double opacity) {
    for (final MapEntry(key: kind, value: lines) in lit.byLight.entries) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        lines,
        Paint()
          ..color = lightColours[kind]!.withValues(alpha: opacity)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _halo(Canvas canvas, Float32List lines, double width) =>
      canvas.drawRawPoints(
        ui.PointMode.lines,
        lines,
        Paint()
          ..color = Colors.white
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );

  void _pin(Canvas canvas, Offset at, String letter) {
    canvas
      ..drawCircle(at, 15, Paint()..color = Colors.white)
      ..drawCircle(at, 13, Paint()..color = const Color(0xFF1D1D1F));
    final text = TextPainter(
      text: TextSpan(
        text: letter,
        style: const TextStyle(
          color: Colors.white,
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, at - text.size.center(Offset.zero));
    text.dispose();
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.centre != centre ||
      old.scale != scale ||
      old.light != light ||
      old.short != short ||
      old.shady != shady ||
      old.from != from ||
      old.to != to ||
      old.here != here;
}
