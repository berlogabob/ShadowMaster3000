import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../design/design.dart';
import 'engine.dart';
import 'walk.dart';

extension LightColour on MapColors {
  Color of(Light light) => switch (light) {
    Light.sun => lightSun,
    Light.tree => lightTree,
    Light.building => lightBuilding,
    Light.night => lightNight,
  };
}

/// Houses and trees, recorded once in squares so that only visible ones are
/// drawn.
class _Backdrop {
  _Backdrop(City city, this.colours) {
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
    final fill = Paint()..color = colours.mapHouse;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4
      ..color = colours.mapHouseEdge;
    final green = Paint()..color = colours.mapTree;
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
  final MapColors colours;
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
  State<CityMap> createState() => CityMapState();
}

class CityMapState extends State<CityMap> {
  _Backdrop? _backdrop;

  /// Place in the middle of the screen, in metres.
  late Offset _centre = widget.walk.engine.city.bounds.center;

  /// Screen points per metre.
  double _scale = 0;
  double _scaleBefore = 0;
  bool _follow = true;

  /// What part of the city is shown, for drawing the same map in the design.
  @visibleForTesting
  ({Offset centre, double scale}) get view => (centre: _centre, scale: _scale);

  Stage? _stageBefore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colours = context.mapColors;
    if (_backdrop?.colours == colours) return;
    _backdrop?.dispose();
    _backdrop = _Backdrop(widget.walk.engine.city, colours);
  }

  @override
  void dispose() {
    _backdrop?.dispose();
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
                  painter: _MapPainter(
                    walk,
                    _backdrop!,
                    Theme.of(context).textTheme.titleSmall!,
                    _centre,
                    _scale,
                  ),
                ),
              ),
              if (walk.stage == Stage.walking && !_follow)
                Positioned(
                  right: kSpace16,
                  bottom: kSpace16,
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
  _MapPainter(this.walk, this.backdrop, this.letters, this.centre, this.scale)
    : light = walk.light,
      short = walk.stage == Stage.planned ? walk.short : null,
      shady = walk.shady,
      from = walk.from,
      to = walk.to,
      here = walk.here;

  final Walk walk;
  final _Backdrop backdrop;
  final TextStyle letters;
  final Offset centre;
  final double scale;
  final CityLight light;
  final WalkRoute? short, shady;
  final Offset? from, to, here;

  MapColors get colours => backdrop.colours;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(colours.mapGround, BlendMode.src);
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
    _lines(canvas, light.lit, 1.6, routeShown ? kOpacityStreetBehindRoute : 1);
    // Route widths stay the same on the screen at any zoom.
    if (short case final r?) {
      _halo(canvas, r.lines, (kSizeLineShort + 2 * kSizeLineHalo) / scale);
      _lines(canvas, r.lit, kSizeLineShort / scale, 1);
    }
    if (shady case final r?) {
      _halo(canvas, r.lines, (kSizeLineShady + 2 * kSizeLineHalo) / scale);
      _lines(canvas, r.lit, kSizeLineShady / scale, 1);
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
        ..drawCircle(
          screen(p),
          kSizeHere / 2 + kSizeMapHalo,
          Paint()..color = colours.routeHalo,
        )
        ..drawCircle(screen(p), kSizeHere / 2, Paint()..color = colours.here);
    }
  }

  void _lines(Canvas canvas, LitLines lit, double width, double opacity) {
    for (final MapEntry(key: kind, value: lines) in lit.byLight.entries) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        lines,
        Paint()
          ..color = colours.of(kind).withValues(alpha: opacity)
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
          ..color = colours.routeHalo
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );

  void _pin(Canvas canvas, Offset at, String letter) {
    canvas
      ..drawCircle(
        at,
        kSizePin / 2 + kSizeMapHalo,
        Paint()..color = colours.routeHalo,
      )
      ..drawCircle(at, kSizePin / 2, Paint()..color = colours.pin);
    final text = TextPainter(
      text: TextSpan(
        text: letter,
        style: letters.copyWith(color: colours.onPin),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, at - text.size.center(Offset.zero));
    text.dispose();
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.backdrop != backdrop ||
      old.letters != letters ||
      old.centre != centre ||
      old.scale != scale ||
      old.light != light ||
      old.short != short ||
      old.shady != shady ||
      old.from != from ||
      old.to != to ||
      old.here != here;
}
