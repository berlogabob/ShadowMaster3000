import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'engine.dart';

enum Stage { choosing, planned, walking, arrived }

/// Things worth telling the walker.
enum Notice { betterShade, strayed, arrived, tooFar, noPath, outside, noGps }

/// Everything the screen shows, and all decisions behind its buttons.
///
/// A trial walk runs the same code as a real one, only with a made-up walker
/// and a clock that runs [trialSpeed] times faster.
class Walk extends ChangeNotifier {
  Walk(this.engine, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    refreshLight();
  }

  static const trialSpeed = 20;
  static const _walkingPace = 1.3; // m/s

  final Engine engine;
  final DateTime Function() _clock;

  Stage stage = Stage.choosing;
  Offset? from, to;

  /// The next tap on the map sets the start rather than the destination.
  bool choosingStart = true;

  /// 0 = shortest, 1 = maximum shade.
  double balance = 0.5;

  /// The "real-time shade" checkbox.
  bool live = true;

  /// Chosen departure; null means now.
  DateTime? departure;

  WalkRoute? short, shady;
  Offset? here;
  bool trial = false;
  late CityLight light;
  void Function(Notice)? onNotice;

  DateTime? _trialTime;
  DateTime? _lightAt;
  Timer? _timer;

  DateTime get now => _trialTime ?? _clock();
  DateTime get shownTime => stage == Stage.walking || stage == Stage.arrived
      ? now
      : departure ?? _clock();

  void tapMap(Offset place) {
    if (stage == Stage.walking || stage == Stage.arrived) return;
    if (choosingStart) {
      setStart(place);
    } else {
      to = place;
      _plan();
    }
  }

  void setStart(Offset place) {
    from = place;
    choosingStart = false;
    _plan();
  }

  void chooseStart(bool start) {
    choosingStart = start;
    notifyListeners();
  }

  void setDeparture(DateTime? time) {
    departure = time;
    refreshLight();
    _plan();
  }

  void setBalance(double value) {
    balance = value;
    stage == Stage.walking ? _adjust() : _plan();
  }

  void setLive(bool value) {
    live = value;
    if (stage == Stage.walking) _adjust();
    notifyListeners();
  }

  void start({required bool trial}) {
    if (stage != Stage.planned) return;
    this.trial = trial;
    // A real walk always happens now, whatever time was looked at before.
    _trialTime = trial ? shownTime : null;
    try {
      here = from;
      shady = engine.start(from!, to!, now, balance, live: live).ahead;
      stage = Stage.walking;
    } on EngineException catch (e) {
      _trialTime = null;
      _report(e);
    }
    refreshLight();
    _timer?.cancel();
    if (stage == Stage.walking) {
      _timer = trial
          ? Timer.periodic(
              const Duration(milliseconds: 200),
              (_) => trialStep(const Duration(milliseconds: 200) * trialSpeed),
            )
          // Someone who stands still gets no new positions, but the sun moves.
          : Timer.periodic(const Duration(seconds: 15), (_) => lookAgain());
    }
    notifyListeners();
  }

  /// Moves the made-up walker.
  void trialStep(Duration time) {
    if (!trial || stage != Stage.walking) return;
    _trialTime = _trialTime!.add(time);
    final metres = _walkingPace * time.inMilliseconds / 1000;
    moveTo(shady!.pointAt(metres));
  }

  /// The made-up walker stops for a coffee.
  void trialPause(Duration time) {
    if (!trial || stage != Stage.walking) return;
    _trialTime = _trialTime!.add(time);
    lookAgain();
  }

  void moveTo(Offset place) {
    here = place;
    lookAgain();
  }

  /// Recalculates with the current place and time.
  void lookAgain() {
    if (stage != Stage.walking) return;
    try {
      final progress = engine.update(here!, now);
      shady = progress.ahead;
      switch (progress.event) {
        case 'better_shade':
          onNotice?.call(Notice.betterShade);
        case 'strayed':
          onNotice?.call(Notice.strayed);
        case 'arrived':
          stage = Stage.arrived;
          _timer?.cancel();
          onNotice?.call(Notice.arrived);
      }
    } on EngineException catch (e) {
      _report(e);
    }
    if (_lightAt == null || now.difference(_lightAt!).inMinutes.abs() >= 2) {
      refreshLight();
    }
    notifyListeners();
  }

  void stop() {
    _timer?.cancel();
    engine.stop();
    _trialTime = null;
    trial = false;
    here = null;
    stage = Stage.choosing;
    refreshLight();
    _plan();
  }

  void refreshLight() {
    _lightAt = shownTime;
    light = engine.light(shownTime);
    notifyListeners();
  }

  void _adjust() {
    try {
      shady = engine.adjust(now, balance, live: live).ahead;
    } on EngineException catch (e) {
      _report(e);
    }
    notifyListeners();
  }

  void _plan() {
    if (from != null && to != null) {
      try {
        final plan = engine.plan(from!, to!, shownTime, balance);
        short = plan.short;
        shady = plan.shady;
        stage = Stage.planned;
      } on EngineException catch (e) {
        short = shady = null;
        stage = Stage.choosing;
        _report(e);
      }
    }
    notifyListeners();
  }

  void _report(EngineException e) =>
      onNotice?.call(e.code == 'too_far' ? Notice.tooFar : Notice.noPath);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
