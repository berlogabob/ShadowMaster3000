import 'dart:convert';
import 'dart:math' as math;

/// What a place is, which gives it its icon and its second line.
enum PlaceKind {
  street,
  square,
  park,
  viewpoint,
  sight,
  hotel,
  health,
  station,
  church,
  school,
  place,

  /// Where the walker is.
  here,

  /// A spot on the map or typed coordinates.
  spot,
}

/// Somewhere to walk to. Favourites are places too.
class Place {
  const Place({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.kind = PlaceKind.place,
    this.note = '',
  });

  /// Empty for a spot that has no name.
  final String name;
  final double latitude, longitude;
  final PlaceKind kind;

  /// What the user wrote about it.
  final String note;

  String get coordinates =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  /// The same spot, give or take a metre.
  bool sameSpot(Place other) => coordinates == other.coordinates;
}

/// Good enough within a city.
double _metres(double lat, double lon, double lat2, double lon2) => math.sqrt(
  math.pow((lat2 - lat) * 111195, 2) +
      math.pow((lon2 - lon) * 111195 * math.cos(lat * math.pi / 180), 2),
);

/// The names of the city, for the search. Works without a network.
class Places {
  Places(String json)
    : _all = [
        for (final row in (jsonDecode(json) as List).cast<List<dynamic>>())
          _Named(row),
      ];

  final List<_Named> _all;

  /// Places whose name has all the words, best matches first.
  List<Place> search(String query, {Iterable<Place> favourites = const []}) {
    final typed = coordinates(query);
    if (typed != null) return [typed];
    final words = fold(query).split(' ')..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const [];

    int? rank(String name) {
      if (!words.every(name.contains)) return null;
      if (name.startsWith(words.first)) return 0;
      return ' $name'.contains(' ${words.first}') ? 1 : 2;
    }

    final found =
        <(int, String, Place)>[
          for (final p in favourites)
            if (rank(fold(p.name)) != null) (-1, fold(p.name), p),
          for (final p in _all)
            if (rank(p.folded) case final r?) (r, p.folded, p.place),
        ]..sort((a, b) {
          // The shortest name has the least that was not asked for.
          final order = a.$1 != b.$1 ? a.$1 - b.$1 : a.$2.length - b.$2.length;
          return order != 0 ? order : a.$2.compareTo(b.$2);
        });
    return [for (final (_, _, place) in found.take(40)) place];
  }

  /// What is at this spot: a named place, else its street, else nothing.
  Place at(double latitude, double longitude) {
    var name = '';
    var best = double.infinity;
    for (final p in _all) {
      final street = p.place.kind == PlaceKind.street;
      // A street runs past many doors, so a place with its own name wins.
      final reach = street ? 40.0 : 15.0;
      for (var i = 0; i + 1 < p.points.length; i += 2) {
        final metres = _metres(
          latitude,
          longitude,
          p.points[i],
          p.points[i + 1],
        );
        final weight = metres + (street ? 100 : 0);
        if (metres <= reach && weight < best) {
          best = weight;
          name = p.place.name;
        }
      }
    }
    return Place(
      name: name,
      latitude: latitude,
      longitude: longitude,
      kind: PlaceKind.spot,
    );
  }
}

class _Named {
  _Named(List<dynamic> row)
    : points = [for (final v in row.skip(2)) (v as num).toDouble()],
      place = Place(
        kind: PlaceKind.values.byName(row[0] as String),
        name: row[1] as String,
        latitude: (row[2] as num).toDouble(),
        longitude: (row[3] as num).toDouble(),
      ),
      folded = fold(row[1] as String);

  final Place place;
  final String folded;

  /// `[lat, lon, ...]`, several along a street.
  final List<double> points;
}

/// "38.7139, -9.1394" as a place.
Place? coordinates(String text) {
  final match = RegExp(r'^\s*(-?\d{1,2}\.\d+)[,;\s]+(-?\d{1,3}\.\d+)\s*$')
      .firstMatch(text);
  if (match == null) return null;
  final latitude = double.parse(match[1]!);
  final longitude = double.parse(match[2]!);
  if (!validCoordinates(latitude, longitude)) return null;
  return Place(
    name: '',
    latitude: latitude,
    longitude: longitude,
    kind: PlaceKind.spot,
  );
}

bool validCoordinates(double latitude, double longitude) =>
    latitude.abs() <= 90 && longitude.abs() <= 180;

const _accents = {
  'a': 'áàâãäå',
  'c': 'ç',
  'e': 'éèêë',
  'i': 'íìîï',
  'n': 'ñ',
  'o': 'óòôõöø',
  'u': 'úùûü',
  'y': 'ýÿ',
  'е': 'ё',
};
final _plain = {
  for (final MapEntry(key: plain, value: marked) in _accents.entries)
    for (final letter in marked.split('')) letter: plain,
};

/// Lower case, no accents and no punctuation: "São" is found by "sao".
String fold(String text) => text
    .toLowerCase()
    .split('')
    .map((c) => _plain[c] ?? c)
    .join()
    .replaceAll(RegExp(r'''[\s\-.,'’"()/]+'''), ' ')
    .trim();
