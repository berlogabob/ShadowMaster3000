import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/src/app_data.dart';
import 'package:shadowmaster/src/city_map.dart';
import 'package:shadowmaster/src/places.dart';
import 'package:shadowmaster/src/walk.dart';

/// Brings the app into the state each design frame shows. From Rossio to the
/// Alfama viewpoints, on a July afternoon.
final frameStates = <String, Future<void> Function(AppData, WidgetTester)>{
  'welcome': (_, _) async {},
  'home': (d, _) async => _save(d),
  'place_card': (d, t) async => _tap(d, t, 38.7118, -9.1300),
  'place_saved': (d, t) async {
    _save(d);
    await _tap(d, t, _viewpoint.latitude, _viewpoint.longitude);
  },
  'choose_start': (d, t) async {
    await _tap(d, t, 38.7118, -9.1300);
    await _press(t, 'Сюда');
  },
  'search_start': (d, t) async {
    _save(d);
    await _tap(d, t, 38.7118, -9.1300);
    await _press(t, 'Сюда');
    await _press(t, 'Откуда');
  },
  'search_results': (_, t) async {
    await _press(t, 'Найти место или улицу');
    await t.enterText(find.byType(TextField), 'rossio');
  },
  'planned': _plan,
  'planned_max_shade': (d, t) async {
    await _plan(d, t);
    d.walk.setBalance(1);
  },
  'planned_night': (d, t) async {
    await _plan(d, t);
    d.walk.setDeparture(DateTime(2027, 7, 15, 22, 30));
  },
  'planned_no_gps': (d, t) async {
    await _plan(d, t);
    d.walk.onNotice!(Notice.noGps);
  },
  'walking': (d, t) async {
    await _plan(d, t);
    d.walk.start(trial: false);
  },
  'walking_better_shade': (d, t) async {
    await _plan(d, t);
    d.walk
      ..start(trial: false)
      ..onNotice!(Notice.betterShade);
  },
  'walking_trial': (d, t) async {
    await _plan(d, t);
    d.walk.start(trial: true);
  },
  'arrived': (d, t) async {
    await _plan(d, t);
    final w = d.walk..start(trial: true);
    for (var i = 0; i < 2000 && w.stage == Stage.walking; i++) {
      await t.pump(); // the map follows the walker
      w.trialStep(const Duration(seconds: 4));
    }
    expect(w.stage, Stage.arrived);
  },
  'favourites': (d, t) async {
    _save(d);
    await _open(t, 'Избранное');
  },
  'favourites_menu': (d, t) async {
    _save(d);
    await _open(t, 'Избранное');
    await _open(t, 'Ещё');
  },
  'favourites_empty': (_, t) => _open(t, 'Избранное'),
  'favourite_edit': (d, t) async {
    _save(d);
    await _open(t, 'Избранное');
    await t.tap(find.byTooltip('Изменить').first);
    await t.pumpAndSettle();
  },
  'settings': (_, t) => _open(t, 'Настройки'),
  'about': (_, t) async {
    await _open(t, 'Настройки');
    await _press(t, 'О приложении');
  },
};

const _viewpoint = Place(
  name: 'Miradouro de Santa Luzia',
  note: 'После шести вечера тут уже тень',
  latitude: 38.71163,
  longitude: -9.13020,
);

void _save(AppData d) => d.favourites.addAll(const [
  _viewpoint,
  Place(
    name: 'Кофе у театра',
    note: 'Столики под деревьями',
    latitude: 38.71060,
    longitude: -9.14180,
  ),
  Place(name: 'Praça da Figueira', latitude: 38.71360, longitude: -9.13800),
  Place(name: 'Livraria Lello', latitude: 41.14690, longitude: -8.61480),
]);

Future<void> _tap(AppData d, WidgetTester t, double lat, double lon) async {
  await t.pump();
  final map = find.byType(CityMap);
  final (:centre, :scale) = t.state<CityMapState>(map).view;
  final away = (d.city.fromGps(lat, lon) - centre) * scale;
  await t.tapAt(t.getCenter(map) + Offset(away.dx, -away.dy));
  await t.pumpAndSettle();
}

Future<void> _press(WidgetTester t, String words) async {
  await t.tap(find.text(words));
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t, String tooltip) async {
  await t.tap(find.byTooltip(tooltip));
  await t.pumpAndSettle();
}

Future<void> _plan(AppData d, WidgetTester t) async {
  await _tap(d, t, 38.7139, -9.1394);
  await _press(t, 'Отсюда');
  await _tap(d, t, 38.7118, -9.1300);
  await _press(t, 'Сюда');
}
