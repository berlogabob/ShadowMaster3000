//! Sun position from the low-precision solar equations of the Astronomical
//! Almanac (about 0.01° between 1950 and 2050), with refraction near the
//! horizon.

use crate::geo::LatLon;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sun {
    /// Degrees clockwise from true north.
    pub azimuth: f64,
    /// Degrees above the horizontal, as seen (refraction included).
    pub elevation: f64,
}

impl Sun {
    pub fn is_up(&self) -> bool {
        self.elevation > 0.0
    }

    pub fn at(unix_seconds: f64, place: LatLon) -> Sun {
        // Days since J2000.0 (2000-01-01 12:00 UTC).
        let n = unix_seconds / 86_400.0 - 10_957.5;
        let mean_longitude = (280.460 + 0.985_647_4 * n).rem_euclid(360.0);
        let anomaly = (357.528 + 0.985_600_3 * n).rem_euclid(360.0).to_radians();
        let ecliptic_longitude =
            (mean_longitude + 1.915 * anomaly.sin() + 0.020 * (2.0 * anomaly).sin()).to_radians();
        let obliquity = (23.439 - 0.000_000_4 * n).to_radians();

        let right_ascension =
            (obliquity.cos() * ecliptic_longitude.sin()).atan2(ecliptic_longitude.cos());
        let declination = (obliquity.sin() * ecliptic_longitude.sin()).asin();

        let sidereal_deg = (280.460_618_37 + 360.985_647_366_29 * n).rem_euclid(360.0);
        let hour_angle = (sidereal_deg + place.lon).to_radians() - right_ascension;

        let lat = place.lat.to_radians();
        let elevation = (lat.sin() * declination.sin()
            + lat.cos() * declination.cos() * hour_angle.cos())
        .asin();
        let azimuth =
            (-hour_angle.sin()).atan2(declination.tan() * lat.cos() - lat.sin() * hour_angle.cos());

        let elevation = elevation.to_degrees();
        Sun {
            azimuth: azimuth.to_degrees().rem_euclid(360.0),
            elevation: elevation + refraction(elevation),
        }
    }
}

/// Saemundsson's formula, in degrees.
fn refraction(elevation: f64) -> f64 {
    if elevation < -1.0 {
        return 0.0;
    }
    1.02 / (elevation + 10.3 / (elevation + 5.11)).to_radians().tan() / 60.0
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Worked example from the NREL Solar Position Algorithm report
    /// (Reda & Andreas, NREL/TP-560-34302): 2003-10-17 12:30:30 UTC-7.
    #[test]
    fn matches_the_nrel_reference_case() {
        let sun = Sun::at(
            1_066_419_030.0,
            LatLon {
                lat: 39.742476,
                lon: -105.1786,
            },
        );
        assert!((sun.azimuth - 194.34024).abs() < 0.03, "{sun:?}");
        assert!((sun.elevation - (90.0 - 50.11162)).abs() < 0.03, "{sun:?}");
    }

    #[test]
    fn lisbon_day_has_the_right_shape() {
        let lisbon = LatLon {
            lat: 38.71,
            lon: -9.137,
        };
        // 2027-07-15 00:00 UTC
        let midnight = 1_815_609_600.0;
        let at = |h: f64| Sun::at(midnight + h * 3600.0, lisbon);
        assert!(!at(1.0).is_up());
        assert!((80.0..100.0).contains(&at(8.0).azimuth));
        assert!(at(12.7).elevation > 72.0);
        assert!((260.0..280.0).contains(&at(17.5).azimuth));
    }
}
