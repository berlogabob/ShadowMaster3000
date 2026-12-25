import unittest

from fetch_city import foot_allowed, is_covered, is_station_or_indoors, number, quadkey, walk_kind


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


if __name__ == "__main__":
    unittest.main()
