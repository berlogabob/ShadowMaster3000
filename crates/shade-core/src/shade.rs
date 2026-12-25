//! Horizon profiles: for one spot on a pavement, how high the sky is blocked
//! in each compass direction. One profile answers for every day and minute.

use crate::sun::Sun;
use serde::{Deserialize, Serialize};

/// Number of compass directions stored per spot.
pub const DIRECTIONS: usize = 36;
const STEP_DEG: f64 = 360.0 / DIRECTIONS as f64;

/// Blocked angle per direction, 0..=255 for 0°..90°. Direction `i` looks
/// towards azimuth `i * 10°`. Empty means nothing blocks the sky.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Horizon(Vec<u8>);

impl Horizon {
    pub fn from_fn(mut blocked_deg: impl FnMut(f64) -> f64) -> Self {
        let bytes: Vec<u8> = (0..DIRECTIONS)
            .map(|i| {
                let deg = blocked_deg(i as f64 * STEP_DEG).clamp(0.0, 90.0);
                (deg / 90.0 * 255.0).round() as u8
            })
            .collect();
        if bytes.iter().all(|b| *b == 0) {
            Self(Vec::new())
        } else {
            Self(bytes)
        }
    }

    pub fn is_valid(&self) -> bool {
        self.0.is_empty() || self.0.len() == DIRECTIONS
    }

    /// Blocked angle in degrees towards an azimuth, interpolated between the
    /// two nearest stored directions.
    pub fn blocked_deg(&self, azimuth: f64) -> f64 {
        if self.0.is_empty() {
            return 0.0;
        }
        let pos = azimuth.rem_euclid(360.0) / STEP_DEG;
        let i = pos as usize % DIRECTIONS;
        let t = pos.fract();
        let a = f64::from(self.0[i]);
        let b = f64::from(self.0[(i + 1) % DIRECTIONS]);
        (a + (b - a) * t) / 255.0 * 90.0
    }

    pub fn hides(&self, sun: Sun) -> bool {
        self.blocked_deg(sun.azimuth) > sun.elevation
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Light {
    /// The sun is below the horizon.
    Night,
    Building,
    Tree,
    Sun,
}

impl Light {
    /// Share of direct sun that reaches a person.
    pub fn exposure(self, tree_transmission: f64) -> f64 {
        match self {
            Light::Night | Light::Building => 0.0,
            Light::Tree => tree_transmission,
            Light::Sun => 1.0,
        }
    }
}

pub fn light_at(buildings: &Horizon, trees: &Horizon, sun: Sun) -> Light {
    if !sun.is_up() {
        Light::Night
    } else if buildings.hides(sun) {
        Light::Building
    } else if trees.hides(sun) {
        Light::Tree
    } else {
        Light::Sun
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sun(azimuth: f64, elevation: f64) -> Sun {
        Sun { azimuth, elevation }
    }

    #[test]
    fn wall_to_the_south_hides_low_sun_only() {
        let wall = Horizon::from_fn(|az| {
            if (90.0..=270.0).contains(&az) {
                45.0
            } else {
                0.0
            }
        });
        let none = Horizon::default();
        assert_eq!(light_at(&wall, &none, sun(180.0, 40.0)), Light::Building);
        assert_eq!(light_at(&wall, &none, sun(180.0, 50.0)), Light::Sun);
        assert_eq!(light_at(&wall, &none, sun(0.0, 40.0)), Light::Sun);
        assert_eq!(light_at(&none, &wall, sun(180.0, 40.0)), Light::Tree);
        assert_eq!(light_at(&wall, &none, sun(180.0, -1.0)), Light::Night);
    }

    #[test]
    fn interpolates_across_north() {
        let h = Horizon::from_fn(|az| if az == 0.0 { 60.0 } else { 0.0 });
        assert!((h.blocked_deg(355.0) - 30.0).abs() < 0.3);
        assert!((h.blocked_deg(5.0) - 30.0).abs() < 0.3);
    }
}
