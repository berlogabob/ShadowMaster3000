import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/main.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/walk.dart';

/// Set SCREENSHOTS to a folder to also save what the test sees.
final _folder = Platform.environment['SCREENSHOTS'];

Future<void> _save(WidgetTester tester, String name) async {
  if (_folder == null) return;
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(view.paintBounds);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _loadFonts() async {
  final fonts = Platform.environment['FONTS'];
  if (fonts == null) return;
  Future<ByteData> read(String name) async =>
      File('$fonts/$name').readAsBytesSync().buffer.asByteData();
  await (FontLoader('Roboto')
        ..addFont(read('Roboto-Regular.ttf'))
        ..addFont(read('Roboto-Medium.ttf'))
        ..addFont(read('Roboto-Bold.ttf')))
      .load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('MaterialIcons-Regular.otf'))).load();
}

void main() {
  testWidgets('plan, move the slider, walk, wait and stop', (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.localesTestValue = [const Locale('ru')];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final engine = Engine(File('assets/lisbon.smpk').readAsBytesSync());
    final walk = Walk(engine, clock: () => DateTime(2027, 7, 15, 16));
    await tester.pumpWidget(ShadowMasterApp(walk: walk));
    expect(find.text('Нажмите на карту: откуда идём'), findsOneWidget);

    walk
      ..tapMap(engine.city.fromGps(38.7139, -9.1394))
      ..tapMap(engine.city.fromGps(38.7118, -9.1300));
    await tester.pump();
    expect(find.text('Кратчайший'), findsOneWidget);
    await _save(tester, 'plan');

    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(400, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(walk.balance, 1);
    expect(walk.shady!.sun, lessThan(walk.short!.sun));
    await _save(tester, 'max');

    await tester.ensureVisible(find.text('Пробная прогулка'));
    await tester.pump();
    await tester.tap(find.text('Пробная прогулка'));
    await tester.pump();
    final before = walk.shady!.length;
    await tester.pump(const Duration(seconds: 6));
    expect(walk.shady!.length, lessThan(before));
    await _save(tester, 'walk');

    await tester.ensureVisible(find.text('Тень в реальном времени'));
    await tester.pump();
    await tester.tap(find.text('Тень в реальном времени'));
    await tester.pump();
    expect(walk.live, isFalse);

    final time = walk.now;
    await tester.ensureVisible(find.text('Ждать 30 мин'));
    await tester.pump();
    await tester.tap(find.text('Ждать 30 мин'));
    await tester.pump();
    expect(walk.now.difference(time).inMinutes, greaterThanOrEqualTo(30));

    await tester.ensureVisible(find.text('Закончить'));
    await tester.pump();
    await tester.tap(find.text('Закончить'));
    await tester.pump();
    expect(walk.stage, Stage.planned);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    walk.dispose();
    engine.close();
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final engine = Engine(File('assets/lisbon.smpk').readAsBytesSync());
    final walk = Walk(engine, clock: () => DateTime(2027, 7, 15, 16));
    await tester.pumpWidget(ShadowMasterApp(walk: walk));
    walk
      ..setDeparture(DateTime(2027, 7, 15, 12))
      ..tapMap(engine.city.fromGps(38.7139, -9.1394))
      ..tapMap(engine.city.fromGps(38.7118, -9.1300));
    await tester.pump();
    walk.start(trial: true);
    await tester.pump(const Duration(seconds: 1));
    expect(walk.stage, Stage.walking);

    // Overflowing text would have failed the test by now.
    await tester.pumpWidget(const SizedBox());
    walk.dispose();
    engine.close();
  });
}
