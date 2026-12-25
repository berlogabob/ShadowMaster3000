//! Flat local coordinates in metres (x = east, y = north). The projection is
//! good to well under a metre across a city.

use serde::{Deserialize, Serialize};

const EARTH_RADIUS_M: f64 = 6_371_008.8;

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct LatLon {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Point {
    pub x: f32,
    pub y: f32,
}

impl Point {
    pub fn new(x: f64, y: f64) -> Self {
        Self {
            x: x as f32,
            y: y as f32,
        }
    }

    pub fn distance(self, other: Point) -> f64 {
        f64::from(self.x - other.x).hypot(f64::from(self.y - other.y))
    }

    pub fn lerp(self, other: Point, t: f64) -> Point {
        let t = t as f32;
        Point {
            x: self.x + (other.x - self.x) * t,
            y: self.y + (other.y - self.y) * t,
        }
    }
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct Projection {
    pub origin: LatLon,
}

impl Projection {
    pub fn new(origin: LatLon) -> Self {
        Self { origin }
    }

    pub fn to_local(&self, p: LatLon) -> Point {
        let k = EARTH_RADIUS_M.to_radians();
        Point::new(
            (p.lon - self.origin.lon) * k * self.origin.lat.to_radians().cos(),
            (p.lat - self.origin.lat) * k,
        )
    }

    pub fn to_latlon(&self, p: Point) -> LatLon {
        let k = EARTH_RADIUS_M.to_radians();
        LatLon {
            lat: self.origin.lat + f64::from(p.y) / k,
            lon: self.origin.lon + f64::from(p.x) / (k * self.origin.lat.to_radians().cos()),
        }
    }
}

pub fn line_length(line: &[Point]) -> f64 {
    line.windows(2).map(|w| w[0].distance(w[1])).sum()
}

/// The point `at` metres along the line, and the unit direction there.
pub fn point_along(line: &[Point], at: f64) -> (Point, (f64, f64)) {
    let mut left = at.max(0.0);
    let mut last = (line[0], (0.0, 0.0));
    for w in line.windows(2) {
        let len = w[0].distance(w[1]);
        if len == 0.0 {
            continue;
        }
        let dir = (
            f64::from(w[1].x - w[0].x) / len,
            f64::from(w[1].y - w[0].y) / len,
        );
        if left <= len {
            return (w[0].lerp(w[1], left / len), dir);
        }
        left -= len;
        last = (w[1], dir);
    }
    last
}

/// Closest place on the line: (distance to it, metres along the line).
pub fn project_onto(line: &[Point], p: Point) -> (f64, f64) {
    let mut best = (f64::INFINITY, 0.0);
    let mut walked = 0.0;
    for w in line.windows(2) {
        let len = w[0].distance(w[1]);
        let t = if len == 0.0 {
            0.0
        } else {
            let dot = f64::from(p.x - w[0].x) * f64::from(w[1].x - w[0].x)
                + f64::from(p.y - w[0].y) * f64::from(w[1].y - w[0].y);
            (dot / (len * len)).clamp(0.0, 1.0)
        };
        let d = w[0].lerp(w[1], t).distance(p);
        if d < best.0 {
            best = (d, walked + t * len);
        }
        walked += len;
    }
    best
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn projection_round_trips() {
        let proj = Projection::new(LatLon {
            lat: 38.71,
            lon: -9.13,
        });
        let p = LatLon {
            lat: 38.7139,
            lon: -9.1394,
        };
        let back = proj.to_latlon(proj.to_local(p));
        assert!((back.lat - p.lat).abs() < 1e-6 && (back.lon - p.lon).abs() < 1e-6);
    }

    #[test]
    fn walks_and_projects_along_a_bent_line() {
        let line = [
            Point::new(0.0, 0.0),
            Point::new(10.0, 0.0),
            Point::new(10.0, 10.0),
        ];
        assert_eq!(line_length(&line), 20.0);
        let (p, dir) = point_along(&line, 15.0);
        assert_eq!((p, dir), (Point::new(10.0, 5.0), (0.0, 1.0)));
        assert_eq!(project_onto(&line, Point::new(13.0, 5.0)), (3.0, 15.0));
    }
}
