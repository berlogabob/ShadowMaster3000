import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/main.dart';
import 'package:shadowmaster/src/city_map.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/file_dialogs.dart';
import 'package:shadowmaster/src/place_files.dart';
import 'package:shadowmaster/src/walk.dart';

import 'support/data.dart';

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
    final data = testData(engine);
    final walk = data.walk;
    await tester.pumpWidget(ShadowMasterApp(data: data));
    expect(find.text('Найти место или улицу'), findsOneWidget);

    walk
      ..setStart(engine.city.fromGps(38.7139, -9.1394), 'Rossio')
      ..setGoal(engine.city.fromGps(38.7118, -9.1300), 'Alfama');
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
    final data = testData(engine);
    final walk = data.walk;
    await tester.pumpWidget(ShadowMasterApp(data: data));
    walk
      ..setDeparture(DateTime(2027, 7, 15, 12))
      ..setStart(engine.city.fromGps(38.7139, -9.1394), 'Rossio')
      ..setGoal(engine.city.fromGps(38.7118, -9.1300), 'Alfama');
    await tester.pump();
    walk.start(trial: true);
    await tester.pump(const Duration(seconds: 1));
    expect(walk.stage, Stage.walking);

    // Overflowing text would have failed the test by now.
    await tester.pumpWidget(const SizedBox());
    walk.dispose();
    engine.close();
  });

  testWidgets('find a place, save it, edit it, delete it, walk there', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.localesTestValue = [const Locale('ru')];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final engine = Engine(File(packFile).readAsBytesSync());
    final data = testData(engine, welcomed: false);
    await tester.pumpWidget(ShadowMasterApp(data: data));
    await tester.tap(find.text('Не сейчас'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Найти место или улицу'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'santa justa');
    await tester.pump();
    await tester.tap(find.text('Elevador de Santa Justa'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pump();
    expect(data.favourites.all.single.name, 'Elevador de Santa Justa');

    await tester.tap(find.byTooltip('Изменить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Утром нет очереди');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Утром нет очереди'), findsOneWidget);

    await tester.tap(find.text('Отсюда'));
    await tester.pump();
    expect(data.walk.fromName, 'Elevador de Santa Justa');

    // The other end from the field at the top.
    await tester.tap(find.text('Куда'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'miradouro luzia');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(data.walk.stage, Stage.planned);

    // The phone's back button leads to the empty map.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(data.walk.from, isNull);

    await tester.tap(find.byTooltip('Избранное'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Изменить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('Здесь пока пусто'), findsOneWidget);
    await tester.tap(find.text('Вернуть'));
    await tester.pumpAndSettle();
    expect(data.favourites.all, hasLength(1));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Offline map'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    data.walk.dispose();
    engine.close();
  });

  testWidgets('import and export go through the file dialogs', (tester) async {
    final engine = Engine(File(packFile).readAsBytesSync());
    final files = _Files();
    final data = testData(engine, files: files);
    await tester.pumpWidget(ShadowMasterApp(data: data));
    await tester.tap(find.byTooltip('Favourites'));
    await tester.pumpAndSettle();

    Future<void> import(String text) async {
      files.next = Uint8List.fromList(utf8.encode(text));
      await tester.tap(find.text('Import from a file'));
      await tester.pumpAndSettle();
    }

    await import('no places here');
    expect(find.textContaining('Could not read'), findsOneWidget);
    await import(
      '<gpx><wpt lat="38.7118" lon="-9.13"><name>Alfama</name></wpt>'
      '<wpt lat="41.15" lon="-8.61"><name>Porto</name></wpt></gpx>',
    );
    expect(find.text('Places added: 2'), findsOneWidget);
    expect(find.text('Outside the map'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export as KMZ'));
    await tester.pumpAndSettle();
    expect(files.savedAs, 'ShadowMaster3000.kmz');
    expect(
      [for (final p in readPlaces(files.saved!)) p.name],
      ['Alfama', 'Porto'],
    );

    await tester.pumpWidget(const SizedBox());
    data.walk.dispose();
    engine.close();
  });

  testWidgets('new pages fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher
      ..textScaleFactorTestValue = 2
      ..localesTestValue = [const Locale('ru')];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final engine = Engine(File(packFile).readAsBytesSync());
    final data = testData(engine, welcomed: false);
    await tester.pumpWidget(ShadowMasterApp(data: data));
    await tester.tap(find.text('Не сейчас'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(CityMap)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    // The message about the saved place covers the lower part of the screen.
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    for (final page in ['Избранное', 'Настройки']) {
      await tester.tap(find.byTooltip(page));
      await tester.pumpAndSettle();
      if (page == 'Настройки') {
        await tester.scrollUntilVisible(find.text('О приложении'), 100);
        await tester.ensureVisible(find.text('О приложении'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('О приложении'));
        await tester.pumpAndSettle();
        expect(find.text('ShadowMaster3000'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    data.walk.dispose();
    engine.close();
  });
}

/// The phone's file windows, without the phone.
class _Files implements FileDialogs {
  Uint8List? next, saved;
  String? savedAs;

  @override
  Future<Uint8List?> open() async => next;

  @override
  Future<bool> save(String name, Uint8List bytes, String mimeType) async {
    savedAs = name;
    saved = bytes;
    return true;
  }
}
