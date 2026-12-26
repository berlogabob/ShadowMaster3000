import unittest

from fetch_city import (
    foot_allowed, is_covered, is_station_or_indoors, merge_places, number, place_kind, quadkey, walk_kind,
)  # fmt: skip


class Rules(unittest.TestCase):
    def test_dangerous_and_unknown_roads_are_left_out(self):
        road = lambda c, sub=None: {"subtype": "road", "class": c, "subclass": sub}
        for c in ("motorway", "trunk", "cycleway", "unknown"):
            self.assertIsNone(walk_kind(road(c)))
        self.assertEqual(walk_kind(road("footway", "crosswalk")), "crosswalk")
        self.assertEqual(walk_kind(road("primary")), "major_road")
        self.assertIsNone(walk_kind({"subtype": "rail", "class": "tram", "subclass": None}))

    def test_access(self):
        rule = lambda kind, between=None, **when: {
            "access_type": kind, "when": when or None, "between": between,
        }  # fmt: skip
        self.assertTrue(foot_allowed(None, 0, 1))
        self.assertTrue(foot_allowed([rule("denied", heading="backward")], 0, 1))
        self.assertTrue(foot_allowed([rule("denied", mode=["motor_vehicle"])], 0, 1))
        self.assertFalse(foot_allowed([rule("denied")], 0, 1))
        self.assertTrue(
            foot_allowed([rule("denied"), rule("allowed", mode=["foot"])], 0, 1)
        )
        half = [rule("denied", between=[0.0, 0.5])]
        self.assertFalse(foot_allowed(half, 0.0, 0.5))
        self.assertTrue(foot_allowed(half, 0.5, 1.0))

    def test_metro_corridors_are_left_out_but_street_arches_stay(self):
        way = lambda flag, level: {
            "road_flags": [{"values": [flag], "between": None}],
            "level_rules": [{"value": level, "between": None}],
        }
        self.assertTrue(is_station_or_indoors(way("is_indoor", 0), 0, 1))
        self.assertTrue(is_station_or_indoors(way("is_tunnel", -1), 0, 1))
        self.assertFalse(is_station_or_indoors(way("is_tunnel", 0), 0, 1))

    def test_small_parsers(self):
        self.assertTrue(is_covered([{"values": ["is_tunnel"], "between": None}], 0, 1))
        self.assertFalse(is_covered([{"values": ["is_bridge"], "between": None}], 0, 1))
        self.assertEqual(number("12 m"), 12)
        self.assertIsNone(number("tall"))
        self.assertEqual(quadkey(-9.137, 38.71), "033110211")

    def test_searchable_places(self):
        row = lambda group, kind: {"subtype": group, "class": kind}
        self.assertEqual(place_kind(row("religious", "church"), "building"), "church")
        self.assertEqual(place_kind(row(None, None), "building"), "place")
        self.assertIsNone(place_kind(row("transit", "stop_position"), "infrastructure"))
        self.assertIsNone(place_kind(row("military", "military"), "land_use"))
        found = [
            ("station", "Rossio", 38.7138, -9.1392),
            ("station", "Rossio", 38.7139, -9.1394),
            ("place", "Teatro", 38.70, -9.14),
            ("sight", "Teatro", 38.70, -9.14),
        ]
        streets = {"Rossio": [(38.7, -9.1)], "Rua A": [(1.0, 1.0), (1.0, 1.2), (1.0, 1.1)]}
        self.assertEqual(
            merge_places(found, streets),
            [
                ["sight", "Teatro", 38.70, -9.14],
                ["station", "Rossio", 38.7138, -9.1392],
                ["street", "Rua A", 1.0, 1.1, 1.0, 1.0, 1.0, 1.2],
            ],
        )


if __name__ == "__main__":
    unittest.main()
