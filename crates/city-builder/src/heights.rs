//! Decides how tall each building is, and remembers how we know.
//!
//! Sources are asked in order and the first answer wins. A better source (a
//! laser survey, city data) can be plugged in as a `heights.csv` file with
//! `building id,height in metres` lines, without touching the code.

use crate::input::Building;
use anyhow::{Context, Result};
use shade_core::geo::Point;
use std::collections::HashMap;
use std::path::Path;

/// Typical storey, matching the pairs of height and floor tags in Lisbon.
pub const FLOOR_M: f64 = 3.0;
const FALLBACK_M: f64 = 12.0;
const NEIGHBOURS: usize = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Known {
    /// From heights.csv.
    Supplied,
    Tagged,
    Floors,
    /// Median of the nearest known buildings.
    Guessed,
}

#[derive(Clone, Copy, Debug)]
pub struct Height {
    pub metres: f64,
    pub known: Known,
}

pub type Supplied = HashMap<String, f64>;

/// Reads heights.csv if there is one.
pub fn read_supplied(path: &Path) -> Result<Supplied> {
    if !path.exists() {
        return Ok(Supplied::new());
    }
    let text = std::fs::read_to_string(path)?;
    text.lines()
        .enumerate()
        .filter(|(_, l)| !l.trim().is_empty())
        .map(|(n, line)| {
            let parsed = line.rsplit_once(',').and_then(|(id, h)| {
                let h: f64 = h.trim().parse().ok()?;
                (h.is_finite() && h > 0.0).then(|| (id.trim().to_owned(), h))
            });
            parsed
                .with_context(|| format!("{} line {}: expected `id,metres`", path.display(), n + 1))
        })
        .collect()
}

fn centre(b: &Building) -> Point {
    let ring = &b.shape[0];
    let n = ring.len() as f64;
    let sum = ring.iter().fold((0.0, 0.0), |s, p| {
        (s.0 + f64::from(p.x), s.1 + f64::from(p.y))
    });
    Point::new(sum.0 / n, sum.1 / n)
}

pub fn resolve(buildings: &[Building], supplied: &Supplied) -> Vec<Height> {
    let direct: Vec<Option<Height>> = buildings
        .iter()
        .map(|b| {
            let found = |metres, known| Height { metres, known };
            let positive = |v: &f64| *v > 0.0;
            supplied
                .get(&b.id)
                .map(|&h| found(h, Known::Supplied))
                .or_else(|| b.height.filter(positive).map(|h| found(h, Known::Tagged)))
                .or_else(|| {
                    let floors = b.floors.filter(positive);
                    floors.map(|n| found(n * FLOOR_M, Known::Floors))
                })
        })
        .collect();

    let anchors: Vec<(Point, f64)> = buildings
        .iter()
        .zip(&direct)
        .filter_map(|(b, h)| h.map(|h| (centre(b), h.metres)))
        .collect();

    buildings
        .iter()
        .zip(direct)
        .map(|(b, known)| {
            known.unwrap_or_else(|| Height {
                metres: neighbour_median(&anchors, centre(b)),
                known: Known::Guessed,
            })
        })
        .collect()
}

fn neighbour_median(anchors: &[(Point, f64)], at: Point) -> f64 {
    let mut near: Vec<(f64, f64)> = anchors.iter().map(|(p, h)| (p.distance(at), *h)).collect();
    if near.is_empty() {
        return FALLBACK_M;
    }
    if near.len() > NEIGHBOURS {
        near.select_nth_unstable_by(NEIGHBOURS - 1, |a, b| a.0.total_cmp(&b.0));
        near.truncate(NEIGHBOURS);
    }
    near.sort_by(|a, b| a.1.total_cmp(&b.1));
    near[near.len() / 2].1
}

#[cfg(test)]
mod tests {
    use super::*;

    fn house(id: &str, x: f64, height: Option<f64>, floors: Option<f64>) -> Building {
        let ring = [(0.0, 0.0), (5.0, 0.0), (5.0, 5.0), (0.0, 0.0)];
        Building {
            id: id.into(),
            shape: vec![ring.iter().map(|p| Point::new(p.0 + x, p.1)).collect()],
            height,
            floors,
        }
    }

    #[test]
    fn best_source_wins_and_guesses_are_marked() {
        let houses = [
            house("a", 0.0, Some(20.0), Some(4.0)),
            house("b", 10.0, Some(20.0), None),
            house("c", 20.0, None, Some(4.0)),
            house("d", 30.0, None, None),
        ];
        let supplied = Supplied::from([("a".to_owned(), 18.5)]);
        let got: Vec<_> = resolve(&houses, &supplied)
            .iter()
            .map(|h| (h.metres, h.known))
            .collect();
        assert_eq!(
            got,
            [
                (18.5, Known::Supplied),
                (20.0, Known::Tagged),
                (12.0, Known::Floors),
                (18.5, Known::Guessed),
            ]
        );
    }

    #[test]
    fn nothing_known_at_all_still_gives_a_height() {
        let h = resolve(&[house("a", 0.0, None, None)], &Supplied::new());
        assert_eq!((h[0].metres, h[0].known), (FALLBACK_M, Known::Guessed));
    }
}
