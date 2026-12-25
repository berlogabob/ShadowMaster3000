import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Worse fixes than this would throw the walker onto a neighbouring street.
const _usableAccuracyM = 40.0;

/// Asks for permission if needed. False if the walker said no.
Future<bool> gpsAllowed() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  } on Exception {
    return false; // no location service on this device
  }
}

Future<Position?> currentPosition() async {
  if (!await gpsAllowed()) return null;
  try {
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 20),
      ),
    );
  } on Exception {
    return null;
  }
}

Stream<Position> positions() => Geolocator.getPositionStream(
  locationSettings: const LocationSettings(distanceFilter: 5),
).where((p) => p.accuracy <= _usableAccuracyM);
