import 'package:material_ui/material_ui.dart';

import 'places.dart';

IconData iconOf(PlaceKind kind) => switch (kind) {
  PlaceKind.street => Icons.signpost,
  PlaceKind.park => Icons.park,
  PlaceKind.viewpoint => Icons.landscape,
  PlaceKind.sight => Icons.museum,
  PlaceKind.hotel => Icons.hotel,
  PlaceKind.health => Icons.local_hospital,
  PlaceKind.station => Icons.directions_transit,
  PlaceKind.church => Icons.church,
  PlaceKind.school => Icons.school,
  PlaceKind.here => Icons.my_location,
  PlaceKind.square || PlaceKind.place || PlaceKind.spot => Icons.place,
};
