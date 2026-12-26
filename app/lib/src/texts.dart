import 'package:material_ui/material_ui.dart';

import 'places.dart';
import 'walk.dart';

/// All words on the screen, in Russian and English.
class Texts {
  const Texts(this._russian);
  final bool _russian;

  String _t(String ru, String en) => _russian ? ru : en;

  static Texts of(BuildContext context) =>
      Texts(Localizations.localeOf(context).languageCode == 'ru');

  String get findPlace => _t('Найти место или улицу', 'Find a place or street');
  String get tapMap => _t(
    'Нажмите на карту или найдите место, куда хотите дойти в тени',
    'Tap the map or find a place to walk to in the shade',
  );
  String get pickStart => _t(
    'Осталось выбрать, откуда идём: на карте или в поле вверху',
    'Now choose where to start: on the map or in the field above',
  );
  String get pickGoal => _t(
    'Осталось выбрать, куда идём: на карте или в поле вверху',
    'Now choose where to go: on the map or in the field above',
  );
  String get fromHere => _t('Отсюда', 'From here');
  String get toHere => _t('Сюда', 'To here');
  String get close => _t('Закрыть', 'Close');
  String get clear => _t('Очистить', 'Clear');
  String get outsideMap => _t('Вне карты', 'Outside the map');
  String get mapSpot => _t('Точка на карте', 'Spot on the map');

  String get favourites => _t('Избранное', 'Favourites');
  String get save => _t('Сохранить', 'Save');
  String get edit => _t('Изменить', 'Edit');
  String get editPlace => _t('Изменить место', 'Edit place');
  String get delete => _t('Удалить', 'Delete');
  String get undo => _t('Вернуть', 'Undo');
  String get name => _t('Название', 'Name');
  String get note => _t('Заметка', 'Note');
  String get saved => _t('Сохранено в избранное', 'Saved to favourites');
  String get deleted => _t('Место удалено', 'Place deleted');
  String get more => _t('Ещё', 'More');
  String get import => _t('Импорт из файла', 'Import from a file');
  String export(String format) => _t('Экспорт в $format', 'Export as $format');
  String get noFavourites => _t('Здесь пока пусто', 'Nothing here yet');
  String get noFavouritesHint => _t(
    'Нажмите на карту и сохраните место. Или откройте файл KMZ, KML, GPX или '
        'GeoJSON из CoMaps, Organic Maps и других карт.',
    'Tap the map and save a place. Or open a KMZ, KML, GPX or GeoJSON file '
        'from CoMaps, Organic Maps or another map app.',
  );
  String imported(int n) => n == 0
      ? _t('Новых мест в файле нет', 'No new places in this file')
      : _t('Добавлено мест: $n', 'Places added: $n');
  String get badFile => _t(
    'Не получилось прочитать файл. Подходят KMZ, KML, GPX и GeoJSON',
    'Could not read this file. KMZ, KML, GPX and GeoJSON will do',
  );
  String get exported => _t('Файл сохранён', 'File saved');
  String get notExported =>
      _t('Не получилось сохранить файл', 'Could not save the file');

  String get nothingFound => _t('Ничего не нашлось', 'Nothing found');
  String get searchHint => _t(
    'Ищет улицы, площади, музеи, станции и координаты. Номеров домов и '
        'большинства кафе здесь пока нет.',
    'Finds streets, squares, museums, stations and coordinates. House numbers '
        'and most cafés are not here yet.',
  );

  String get settings => _t('Настройки', 'Settings');
  String get theme => _t('Тема', 'Theme');
  String get language => _t('Язык', 'Language');
  String get auto => _t('Авто', 'Auto');
  String get light => _t('Светлая', 'Light');
  String get dark => _t('Тёмная', 'Dark');
  String get offlineMap => _t('Карта без интернета', 'Offline map');
  String mapSize(int bytes) {
    final size = (bytes / 1e6).toStringAsFixed(1);
    return _t(
      'Уже в приложении, $size МБ. Других районов пока нет',
      'Already in the app, $size MB. No other areas yet',
    );
  }

  String get about => _t('О приложении', 'About');
  String version(String v) => _t('Версия $v', 'Version $v');
  String get aboutApp => _t(
    'Пешая навигация, которая ведёт по тени. Бесплатная, с открытым кодом.',
    'Walking navigation that keeps you in the shade. Free and open source.',
  );
  String get careful => _t(
    'Тень рассчитана по карте и на улице ещё не проверена. Не полагайтесь на '
        'неё как на защиту от жары.',
    'Shade is calculated from the map and not yet checked on the street. Do '
        'not rely on it to protect you from heat.',
  );
  String get mapData => _t('Данные карты', 'Map data');
  String get sourceCode => _t('Исходный код', 'Source code');
  String get licence => _t('Лицензия AGPL-3.0', 'AGPL-3.0 licence');
  String get otherLicences =>
      _t('Лицензии библиотек', 'Licences of the libraries');

  String get welcome => _t('Гуляйте в тени', 'Walk in the shade');
  String get welcomeRoute => _t(
    'Путь по тени деревьев и домов на нужный час',
    'A way in the shade of trees and houses, for any hour',
  );
  String get welcomeOffline => _t(
    'Карта Байши и Алфамы в Лиссабоне работает без интернета',
    'The map of Baixa and Alfama in Lisbon works without internet',
  );
  String get private => _t(
    'Местоположение и сохранённые места остаются в телефоне',
    'Your location and saved places stay on the phone',
  );
  String get allowGps =>
      _t('Разрешить местоположение', 'Allow access to location');
  String get later => _t('Не сейчас', 'Not now');

  String placeName(Place place) => place.name.isNotEmpty
      ? place.name
      : place.kind == PlaceKind.here
      ? myPlace
      : mapSpot;

  String kind(PlaceKind kind) => switch (kind) {
    PlaceKind.street => _t('Улица', 'Street'),
    PlaceKind.square => _t('Площадь', 'Square'),
    PlaceKind.park => _t('Парк', 'Park'),
    PlaceKind.viewpoint => _t('Смотровая площадка', 'Viewpoint'),
    PlaceKind.sight => _t('Достопримечательность', 'Sight'),
    PlaceKind.hotel => _t('Гостиница', 'Hotel'),
    PlaceKind.health => _t('Медицина', 'Health'),
    PlaceKind.station => _t('Станция', 'Station'),
    PlaceKind.church => _t('Храм', 'Place of worship'),
    PlaceKind.school => _t('Учёба', 'Education'),
    PlaceKind.place => _t('Место', 'Place'),
    PlaceKind.here => myPlace,
    PlaceKind.spot => mapSpot,
  };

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
      'Это место вне карты. Пока есть только Байша и Алфама в Лиссабоне',
      'This place is outside the map. Only Baixa and Alfama in Lisbon so far',
    ),
    Notice.noGps => _t(
      'Нет доступа к местоположению. Разрешите его в настройках телефона',
      'No access to your location. Allow it in the phone settings',
    ),
  };
}
