import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/main.dart';
import 'package:shadowmaster/src/city_map.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/walk.dart';

import 'support/frame.dart';
import 'support/map_paths.dart';
import 'support/states.dart';

/// Compares each FigCraft frame with the real screen in the same state.
///
///   DESIGN_MAPS=1   writes the maps of the frames to design/figcraft/maps.json
///   DESIGN_SHOTS=1  saves the screens to build/design/, to compare by eye
void main() {
  final writeMaps = Platform.environment.containsKey('DESIGN_MAPS');
  final saveShots = Platform.environment.containsKey('DESIGN_SHOTS');
  const mapsFile = 'design/figcraft/maps.json';
  final saved = (readJson(mapsFile)['maps']! as Map).cast<String, Map>();
  final layers = <String>[];
  final maps = <String, Object?>{};

  late Engine engine;
  setUpAll(() => engine = Engine(File('assets/lisbon.smpk').readAsBytesSync()));
  tearDownAll(() {
    engine.close();
    if (!writeMaps) return;
    File(mapsFile).writeAsStringSync(
      '${const JsonEncoder.withIndent(' ').convert({'layers': layers, 'maps': maps})}\n',
    );
  });

  test('every frame has a state of the app and a map', () {
    final frames = {
      for (final f in Directory('design/figcraft/specs').listSync())
        f.uri.pathSegments.last.replaceAll('.json', ''),
    };
    expect(frameStates.keys.toSet(), frames);
    expect(saved.keys.toSet(), frames, reason: 'run with DESIGN_MAPS=1');
  });

  for (final MapEntry(key: frame, value: bring) in frameStates.entries) {
    for (final brightness in Brightness.values) {
      testWidgets('$frame, ${brightness.name}', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher
          ..localesTestValue = [const Locale('ru')]
          ..platformBrightnessTestValue = brightness;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        final walk = Walk(engine, clock: () => DateTime(2027, 7, 15, 16));
        await tester.pumpWidget(ShadowMasterApp(walk: walk));
        await bring(walk, tester);
        await tester.pump();
        final map = find.byType(CityMap);
        final size = tester.getSize(map);
        if (writeMaps) {
          maps[frame] ??= mapPaths(tester.state(map), size, layers);
        }
        // The message slides in. A trial walk would move on meanwhile.
        if (walk.stage != Stage.walking || !walk.trial) {
          await tester.pump(const Duration(milliseconds: 600));
        }
        if (saveShots) {
          await _save(tester, '${frame}_${brightness.name}');
        }

        expect(
          screenTexts(brightness),
          unorderedEquals(
            frameTexts(readJson('design/figcraft/specs/$frame.json')),
          ),
        );
        if (!writeMaps) {
          expect(saved[frame]!['size'], [
            size.width,
            size.height,
          ], reason: 'the map has another size: run with DESIGN_MAPS=1');
        }

        await tester.pumpWidget(const SizedBox());
        walk
          ..stop()
          ..dispose();
      });
    }
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(view.paintBounds, pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/design/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
