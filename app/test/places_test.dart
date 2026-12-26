import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowmaster/src/app_data.dart';
import 'package:shadowmaster/src/place_files.dart';
import 'package:shadowmaster/src/places.dart';
import 'package:shadowmaster/src/saved.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  const cafe = Place(
    name: 'Кофе & <торты>',
    note: 'Тень до 17:00\nвход со двора',
    latitude: 38.71391,
    longitude: -9.1394,
  );
  const bench = Place(name: 'Banco', latitude: 38.7118, longitude: -9.13);

  group('files', () {
    for (final format in PlaceFormat.values) {
      test('${format.name} brings back what was saved', () {
        final back = readPlaces(writePlaces(const [cafe, bench], format));
        expect([for (final p in back) p.name], [cafe.name, bench.name]);
        expect([for (final p in back) p.note], [cafe.note, '']);
        expect(back.first.sameSpot(cafe), isTrue);
        expect(back.last.sameSpot(bench), isTrue);
      });
    }

    test('KML as CoMaps and Organic Maps write it, tracks left out', () {
      const kml = '''
<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2" xmlns:mwm="https://comaps.app">
<Document>
  <Style id="placemark-red"><IconStyle/></Style>
  <name>Lisboa</name>
  <ExtendedData xmlns:mwm="https://comaps.app"><mwm:name><mwm:lang code="default">Lisboa</mwm:lang></mwm:name></ExtendedData>
  <Placemark>
    <name>Miradouro</name>
    <description><![CDATA[Sombra & <b>vento</b>]]></description>
    <styleUrl>#placemark-red</styleUrl>
    <Point><coordinates>-9.1300,38.7118,12</coordinates></Point>
    <ExtendedData><mwm:name><mwm:lang code="en">Other</mwm:lang></mwm:name></ExtendedData>
  </Placemark>
  <Placemark><name>Track</name>
    <LineString><coordinates>-9.1,38.7 -9.2,38.8</coordinates></LineString>
  </Placemark>
</Document>
</kml>''';
      final zip = ZipEncoder().encodeBytes(
        Archive()
          ..addFile(ArchiveFile.bytes('icon.png', [1, 2, 3]))
          ..addFile(ArchiveFile.bytes('Lisboa.KML', _bytes(kml))),
      );
      for (final file in [_bytes(kml), _bytes('\uFEFF$kml'), zip]) {
        final place = readPlaces(file).single;
        expect(place.name, 'Miradouro');
        expect(place.note, 'Sombra & <b>vento</b>');
        expect(place.sameSpot(bench), isTrue);
      }
    });

    test('GPX way points, without the track', () {
      const gpx = '''
<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
<wpt lat="38.7118" lon="-9.13"><name>A</name><cmt>c</cmt></wpt>
<wpt lat="238" lon="-9.13"><name>nowhere</name></wpt>
<trk><name>T</name><trkseg><trkpt lat="1" lon="2"/></trkseg></trk></gpx>''';
      final place = readPlaces(_bytes(gpx)).single;
      expect((place.name, place.note), ('A', 'c'));
    });

    test('anything else is refused politely', () {
      for (final bytes in [
        Uint8List(0),
        _bytes('hello'),
        _bytes('{"type":"FeatureCollection"}'),
        _bytes('{"type":"FeatureCollection","features":[{"geometry":7}]}'),
        _bytes('[1, 2]'),
        _bytes('<html><body/></html>'),
        _bytes('<kml><Placemark>'),
        _bytes('PK\u0003\u0004 not really a zip'),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
      ]) {
        expect(() => readPlaces(bytes), throwsFormatException);
      }
    });
  });

  group('favourites', () {
    test('survive a restart, and import skips what is there', () async {
      final shelf = MemoryShelf();
      final before = Favourites(shelf)
        ..add(bench)
        ..add(cafe);
      expect(before.addAll(const [bench, cafe]), 0);
      const other = Place(name: 'X', latitude: 1, longitude: 2);
      expect(before.addAll(const [other, other]), 1);

      final after = Favourites(shelf);
      await after.load();
      expect([for (final p in after.all) p.name], [cafe.name, bench.name, 'X']);
      final at = after.remove(after.all[1]);
      expect(after.find(bench), isNull);
      after.add(bench, at: at);
      expect(after.all[1], bench);
    });

    test('damaged ones are kept aside', () async {
      final shelf = MemoryShelf()..values['favourites'] = '{oops';
      await Favourites(shelf).load();
      expect(shelf.values['favourites.broken'], '{oops');
    });
  });

  group('search', () {
    final places = Places(File('assets/lisbon_places.json').readAsStringSync());

    test('forgives accents, case and word order', () {
      expect(places.search('praca comercio').first.name, 'Praça do Comércio');
      expect(places.search('AUGUSTA rua').first.name, 'Rua Augusta');
      expect(places.search('  '), isEmpty);
      expect(places.search('zzz'), isEmpty);
    });

    test('puts favourites first and reads coordinates', () {
      const mine = Place(name: 'My Rossio', latitude: 1, longitude: 2);
      expect(places.search('rossio', favourites: [mine]).first, mine);
      final typed = places.search('38.7139, -9.1394').single;
      expect((typed.latitude, typed.longitude), (38.7139, -9.1394));
      expect(coordinates('99.5, 10.5'), isNull);
    });

    test('names a spot on the map after its street', () {
      expect(places.at(38.7103, -9.1370).name, isNotEmpty);
      expect(places.at(38.0, -9.0).name, isEmpty);
    });
  });

  test('the shown version is the real one', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('\nversion: $appVersion+'),
    );
  });
}
