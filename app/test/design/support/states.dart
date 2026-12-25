import 'package:flutter_test/flutter_test.dart';
import 'package:shadowmaster/src/walk.dart';

/// Brings the app into the state each design frame shows. From Rossio to the
/// Alfama viewpoints, on a July afternoon.
final frameStates = <String, Future<void> Function(Walk, WidgetTester)>{
  'choose_start': (_, _) async {},
  'choose_goal': (w, _) async => _start(w),
  'planned': (w, _) async => _plan(w),
  'planned_max_shade': (w, _) async {
    _plan(w);
    w.setBalance(1);
  },
  'planned_night': (w, _) async {
    _plan(w);
    w.setDeparture(DateTime(2027, 7, 15, 22, 30));
  },
  'planned_no_gps': (w, _) async {
    _plan(w);
    w.onNotice!(Notice.noGps);
  },
  'walking': (w, _) async {
    _plan(w);
    w.start(trial: false);
  },
  'walking_better_shade': (w, _) async {
    _plan(w);
    w
      ..start(trial: false)
      ..onNotice!(Notice.betterShade);
  },
  'walking_trial': (w, _) async {
    _plan(w);
    w.start(trial: true);
  },
  'arrived': (w, tester) async {
    _plan(w);
    w.start(trial: true);
    for (var i = 0; i < 2000 && w.stage == Stage.walking; i++) {
      await tester.pump(); // the map follows the walker
      w.trialStep(const Duration(seconds: 4));
    }
    expect(w.stage, Stage.arrived);
  },
};

void _start(Walk w) => w.tapMap(w.engine.city.fromGps(38.7139, -9.1394));

void _plan(Walk w) {
  _start(w);
  w.tapMap(w.engine.city.fromGps(38.7118, -9.1300));
}
