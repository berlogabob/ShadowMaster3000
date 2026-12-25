import 'walk.dart';

/// All words on the screen, in Russian and English.
class Texts {
  const Texts(this._russian);
  final bool _russian;

  String _t(String ru, String en) => _russian ? ru : en;

  String get tapStart =>
      _t('Нажмите на карту: откуда идём', 'Tap the map: where from');
  String get tapGoal =>
      _t('Нажмите на карту: куда идём', 'Tap the map: where to');
  String get from => _t('Откуда', 'From');
  String get to => _t('Куда', 'To');
  String get myPlace => _t('Моё место', 'My location');
  String get shorter => _t('Короче', 'Shorter');
  String get maxShade => _t('Максимум тени', 'Maximum shade');
  String get live => _t('Тень в реальном времени', 'Real-time shade');
  String get liveHint => _t(
    'Путь меняется вслед за солнцем, даже если вы остановились',
    'The way follows the sun, even while you stand still',
  );
  String get now => _t('Сейчас', 'Now');
  String get go => _t('Идти', 'Go');
  String get trial => _t('Пробная прогулка', 'Trial walk');
  String get pause => _t('Ждать 30 мин', 'Wait 30 min');
  String get stop => _t('Закончить', 'Stop');
  String get arrived => _t('Вы пришли', 'You have arrived');
  String get shortest => _t('Кратчайший', 'Shortest');
  String get shady => _t('По тени', 'Shady');
  String get left => _t('Осталось', 'Left');
  String get night =>
      _t('Солнце зашло, тень не нужна', 'The sun is down, no shade needed');
  String get sun => _t('солнце', 'sun');
  String get trees => _t('деревья', 'trees');
  String get buildings => _t('здания', 'buildings');
  String get calculated => _t(
    'Тень рассчитана, на улице ещё не проверена',
    'Shade is calculated, not yet checked on the street',
  );
  String get trialNote => _t(
    'Пробная прогулка, время идёт в ${Walk.trialSpeed} раз быстрее',
    'Trial walk, time runs ${Walk.trialSpeed} times faster',
  );

  String metres(double m) => m >= 1000
      ? '${(m / 1000).toStringAsFixed(1)} ${_t('км', 'km')}'
      : '${(m / 10).round() * 10} ${_t('м', 'm')}';

  String minutes(double seconds) =>
      '${(seconds / 60).ceil()} ${_t('мин', 'min')}';

  String inSun(double m) =>
      _t('${metres(m)} на солнце', '${metres(m)} in the sun');

  String street(String? name, String kind) =>
      name ??
      switch (kind) {
        'steps' => _t('Лестница', 'Steps'),
        'crosswalk' => _t('Переход', 'Crossing'),
        _ => _t('Дорожка', 'Path'),
      };

  String side(String side) => switch (side) {
    'left' => _t('левая сторона', 'left side'),
    'right' => _t('правая сторона', 'right side'),
    _ => '',
  };

  String then(double m) => _t('через ${metres(m)}', 'in ${metres(m)}');

  String notice(Notice n) => switch (n) {
    Notice.betterShade => _t(
      'Солнце сместилось. Нашёл путь тенистее',
      'The sun has moved. Found a shadier way',
    ),
    Notice.strayed => _t(
      'Вы сошли с пути. Маршрут построен заново',
      'You left the route. Here is a new one',
    ),
    Notice.arrived => arrived,
    Notice.tooFar => _t(
      'Рядом с этой точкой нет улиц',
      'There are no streets near this place',
    ),
    Notice.noPath => _t('Не получилось построить путь', 'Could not find a way'),
    Notice.outside => _t(
      'Вы вне района карты. Выберите точку на карте',
      'You are outside the mapped area. Pick a place on the map',
    ),
    Notice.noGps => _t(
      'Нет доступа к местоположению. Разрешите его в настройках телефона',
      'No access to your location. Allow it in the phone settings',
    ),
  };
}
