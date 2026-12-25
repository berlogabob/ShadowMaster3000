import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowmaster/src/engine.dart';
import 'package:shadowmaster/src/walk.dart';

/// Runs the real engine with the real city.
void main() {
  late Engine engine;
  late Walk walk;
  late List<Notice> notices;
  final afternoon = DateTime.utc(2027, 7, 15, 15);
  // Rossio and the viewpoints of Alfama.
  late Offset rossio, alfama;

  setUpAll(() {
    engine = Engine(File('assets/lisbon.smpk').readAsBytesSync());
    rossio = engine.city.fromGps(38.7139, -9.1394);
    alfama = engine.city.fromGps(38.7118, -9.1300);
  });
  tearDownAll(() => engine.close());

  setUp(() {
    notices = [];
    walk = Walk(engine, clock: () => afternoon)..onNotice = notices.add;
    walk
      ..tapMap(rossio)
      ..tapMap(alfama);
  });
  tearDown(() => walk.dispose());

  test('the slider trades length for shade', () {
    expect(walk.stage, Stage.planned);
    walk.setBalance(0);
    expect(walk.shady!.length, closeTo(walk.short!.length, 0.1));
    var last = walk.shady!;
    for (final position in [0.5, 1.0]) {
      walk.setBalance(position);
      expect(walk.shady!.sun, lessThanOrEqualTo(last.sun));
      expect(walk.shady!.length, greaterThanOrEqualTo(last.length));
      last = walk.shady!;
    }
    expect(last.sun, lessThan(walk.short!.sun * 0.7));
  });

  test('a trial walk arrives', () {
    walk.start(trial: true);
    for (var i = 0; i < 1000 && walk.stage == Stage.walking; i++) {
      walk.trialStep(const Duration(seconds: 4));
    }
    expect(walk.stage, Stage.arrived);
    expect(notices.last, Notice.arrived);
    expect(notices, isNot(contains(Notice.strayed)));
  });

  test('after hours in one place the way follows the sun, if asked to', () {
    double sunAfterWaiting({required bool live}) {
      walk
        ..setLive(live)
        ..setDeparture(DateTime.utc(2027, 7, 15, 9))
        ..start(trial: true)
        ..trialStep(const Duration(seconds: 60))
        ..trialPause(const Duration(hours: 7));
      final sun = walk.shady!.sun;
      walk.stop();
      return sun;
    }

    final without = sunAfterWaiting(live: false);
    expect(notices, isEmpty);
    final with_ = sunAfterWaiting(live: true);
    expect(notices, [Notice.betterShade]);
    expect(with_, lessThan(without));
  });

  test('leaving the way gives a new one', () {
    walk.start(trial: false);
    walk.moveTo(rossio + const Offset(-150, 60));
    expect(notices, [Notice.strayed]);
    expect(walk.stage, Stage.walking);
  });

  test('a place without streets is explained', () {
    walk.stop();
    walk
      ..chooseStart(false)
      ..tapMap(const Offset(900, -900));
    expect(notices, [Notice.tooFar]);
    expect(walk.stage, Stage.choosing);
  });
}
