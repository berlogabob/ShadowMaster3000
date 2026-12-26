import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'places.dart';

/// The formats CoMaps, Organic Maps and other map apps exchange places in.
enum PlaceFormat {
  kmz('application/vnd.google-earth.kmz'),
  gpx('application/gpx+xml'),
  geojson('application/geo+json');

  const PlaceFormat(this.mimeType);
  final String mimeType;
}

/// More than this is no list of places, and could fill the phone's memory.
const _maxBytes = 50 * 1000 * 1000;

/// Reads KML, KMZ, GPX and GeoJSON, whatever the file is called. Tracks and
/// areas are left out. Throws a [FormatException] for any other file.
List<Place> readPlaces(Uint8List bytes) {
  if (bytes.length > _maxBytes) throw const FormatException('too large');
  try {
    if (bytes.length > 1 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final files = ZipDecoder()
          .decodeBytes(bytes)
          .files
          .where((f) => f.isFile && f.name.toLowerCase().endsWith('.kml'));
      if (files.isEmpty ||
          files.fold(0, (sum, f) => sum + f.size) > _maxBytes) {
        throw const FormatException('no KML in the archive');
      }
      return [for (final f in files) ..._readXml(_text(f.readBytes()!))];
    }
    final text = _text(bytes);
    return text.startsWith('<') ? _readXml(text) : _readGeoJson(text);
  } on FormatException {
    rethrow;
  } on Exception catch (e) {
    throw FormatException('$e');
  } on TypeError catch (e) {
    throw FormatException('$e'); // JSON of another shape
  } on RangeError catch (e) {
    throw FormatException('$e'); // a broken archive
  }
}

Uint8List writePlaces(List<Place> places, PlaceFormat format) =>
    switch (format) {
      PlaceFormat.kmz => ZipEncoder().encodeBytes(
        Archive()..addFile(ArchiveFile.bytes('doc.kml', _utf8(_kml(places)))),
      ),
      PlaceFormat.gpx => _utf8(_gpx(places)),
      PlaceFormat.geojson => _utf8(geoJson(places)),
    };

Uint8List _utf8(String text) => Uint8List.fromList(utf8.encode(text));

String _text(Uint8List bytes) =>
    utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', '').trim();

Place? _place(String? name, String? note, double? lat, double? lon) =>
    lat == null || lon == null || !validCoordinates(lat, lon)
    ? null
    : Place(
        name: name?.trim() ?? '',
        note: note?.trim() ?? '',
        latitude: lat,
        longitude: lon,
      );

List<Place> _readXml(String text) {
  final root = XmlDocument.parse(text).rootElement;
  String? child(XmlElement e, String name) =>
      e.childElements.where((c) => c.name.local == name).firstOrNull?.innerText;
  Iterable<XmlElement> all(XmlElement e, String name) =>
      e.descendantElements.where((c) => c.name.local == name);

  final found = switch (root.name.local) {
    'gpx' => all(root, 'wpt').map(
      (e) => _place(
        child(e, 'name'),
        child(e, 'desc') ?? child(e, 'cmt'),
        double.tryParse(e.getAttribute('lat') ?? ''),
        double.tryParse(e.getAttribute('lon') ?? ''),
      ),
    ),
    'kml' => all(root, 'Placemark').map((e) {
      final point = all(e, 'Point').firstOrNull;
      if (point == null) return null;
      final numbers = (child(point, 'coordinates') ?? '').split(',');
      if (numbers.length < 2) return null;
      return _place(
        child(e, 'name'),
        child(e, 'description'),
        double.tryParse(numbers[1].trim()),
        double.tryParse(numbers[0].trim()),
      );
    }),
    final other => throw FormatException('unknown format $other'),
  };
  return found.nonNulls.toList();
}

List<Place> _readGeoJson(String text) {
  final json = jsonDecode(text) as Map<String, dynamic>;
  final features = switch (json['type']) {
    'FeatureCollection' => json['features'] as List,
    'Feature' => [json],
    _ => throw const FormatException('not GeoJSON'),
  };
  return features
      .cast<Map<String, dynamic>>()
      .map((f) {
        final geometry = f['geometry'] as Map<String, dynamic>?;
        if (geometry?['type'] != 'Point') return null;
        final at = (geometry!['coordinates'] as List).cast<num>();
        final about = f['properties'] as Map<String, dynamic>? ?? const {};
        return _place(
          (about['name'] ?? about['title']) as String?,
          (about['description'] ?? about['desc']) as String?,
          at[1].toDouble(),
          at[0].toDouble(),
        );
      })
      .nonNulls
      .toList();
}

String _kml(List<Place> places) {
  final xml = XmlNodeBuilder()
    ..processing('xml', 'version="1.0" encoding="UTF-8"');
  xml.element(
    'kml',
    attributes: {'xmlns': 'http://www.opengis.net/kml/2.2'},
    nest: () => xml.element(
      'Document',
      nest: () {
        xml.element('name', nest: 'ShadowMaster3000');
        for (final p in places) {
          xml.element(
            'Placemark',
            nest: () {
              xml.element('name', nest: _safe(p.name));
              if (p.note.isNotEmpty) {
                xml.element('description', nest: _safe(p.note));
              }
              xml.element(
                'Point',
                nest: () => xml.element(
                  'coordinates',
                  nest: '${p.longitude},${p.latitude}',
                ),
              );
            },
          );
        }
      },
    ),
  );
  return xml.buildDocument().toXmlString();
}

String _gpx(List<Place> places) {
  final xml = XmlNodeBuilder()
    ..processing('xml', 'version="1.0" encoding="UTF-8"');
  xml.element(
    'gpx',
    attributes: {
      'xmlns': 'http://www.topografix.com/GPX/1/1',
      'version': '1.1',
      'creator': 'ShadowMaster3000',
    },
    nest: () {
      for (final p in places) {
        xml.element(
          'wpt',
          attributes: {'lat': '${p.latitude}', 'lon': '${p.longitude}'},
          nest: () {
            xml.element('name', nest: _safe(p.name));
            if (p.note.isNotEmpty) xml.element('desc', nest: _safe(p.note));
          },
        );
      }
    },
  );
  return xml.buildDocument().toXmlString();
}

/// XML has no way to write most control characters.
String _safe(String text) =>
    text.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String geoJson(List<Place> places) => jsonEncode({
  'type': 'FeatureCollection',
  'features': [
    for (final p in places)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [p.longitude, p.latitude],
        },
        'properties': {
          'name': p.name,
          if (p.note.isNotEmpty) 'description': p.note,
        },
      },
  ],
});
