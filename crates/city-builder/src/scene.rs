//! Buildings and trees as obstacles, and the question "how high is the sky
//! blocked in this direction?".

use crate::heights::{Height, Known};
use crate::input::{Building, Polygon, Tree};
use shade_core::geo::Point;
use shade_core::pack::Sample;
use shade_core::shade::{DIRECTIONS, Horizon};
use std::collections::HashMap;

/// Height of a walker's head and shoulders.
const EYE_M: f64 = 1.5;
/// Obstacles further away only matter when the sun is nearly down.
const REACH_M: f64 = 300.0;
const CELL_M: f64 = 20.0;

struct Block {
    shape: Polygon,
    height: f64,
    guessed: bool,
}

struct Wall {
    a: Point,
    b: Point,
    block: u32,
}

type Grid = HashMap<(i32, i32), Vec<u32>>;

pub struct Scene {
    blocks: Vec<Block>,
    walls: Vec<Wall>,
    trees: Vec<Tree>,
    wall_grid: Grid,
    block_grid: Grid,
    tree_grid: Grid,
    tallest: f64,
    tallest_tree: f64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Skyline {
    pub deg: f64,
    pub guessed: bool,
}

fn cell(v: f64) -> i32 {
    (v / CELL_M).floor() as i32
}

fn insert(grid: &mut Grid, (x0, y0): (f64, f64), (x1, y1): (f64, f64), id: u32) {
    for cx in cell(x0)..=cell(x1) {
        for cy in cell(y0)..=cell(y1) {
            grid.entry((cx, cy)).or_default().push(id);
        }
    }
}

fn bounds(points: &[Point]) -> ((f64, f64), (f64, f64)) {
    let mut lo = (f64::INFINITY, f64::INFINITY);
    let mut hi = (f64::NEG_INFINITY, f64::NEG_INFINITY);
    for p in points {
        let (x, y) = (f64::from(p.x), f64::from(p.y));
        lo = (lo.0.min(x), lo.1.min(y));
        hi = (hi.0.max(x), hi.1.max(y));
    }
    (lo, hi)
}

fn contains(shape: &Polygon, p: Point) -> bool {
    let (px, py) = (f64::from(p.x), f64::from(p.y));
    let mut inside = false;
    for w in shape.iter().flat_map(|ring| ring.windows(2)) {
        let (ax, ay) = (f64::from(w[0].x), f64::from(w[0].y));
        let (bx, by) = (f64::from(w[1].x), f64::from(w[1].y));
        if (ay > py) != (by > py) && px < ax + (py - ay) / (by - ay) * (bx - ax) {
            inside = !inside;
        }
    }
    inside
}

/// Distance along the ray to the wall, if the ray meets it.
fn hit(from: Point, dir: (f64, f64), wall: &Wall) -> Option<f64> {
    let (ax, ay) = (f64::from(wall.a.x - from.x), f64::from(wall.a.y - from.y));
    let (ex, ey) = (
        f64::from(wall.b.x - wall.a.x),
        f64::from(wall.b.y - wall.a.y),
    );
    let det = dir.1 * ex - dir.0 * ey;
    if det.abs() < 1e-9 {
        return None;
    }
    let along = (ay * ex - ax * ey) / det;
    let on_wall = (dir.0 * ay - dir.1 * ax) / det;
    (along >= 0.0 && (0.0..=1.0).contains(&on_wall)).then_some(along)
}

fn direction(azimuth: f64) -> (f64, f64) {
    let a = azimuth.to_radians();
    (a.sin(), a.cos())
}

fn angle(rise: f64, distance: f64) -> f64 {
    rise.max(0.0).atan2(distance.max(0.01)).to_degrees()
}

impl Scene {
    pub fn new(buildings: Vec<Building>, heights: &[Height], trees: Vec<Tree>) -> Scene {
        let mut scene = Scene {
            blocks: Vec::new(),
            walls: Vec::new(),
            tallest: heights.iter().fold(0.0, |m, h| m.max(h.metres)),
            tallest_tree: trees.iter().fold(0.0, |m, t| m.max(t.height)),
            trees,
            wall_grid: Grid::new(),
            block_grid: Grid::new(),
            tree_grid: Grid::new(),
        };
        for (b, h) in buildings.into_iter().zip(heights) {
            let id = scene.blocks.len() as u32;
            for w in b.shape.iter().flat_map(|ring| ring.windows(2)) {
                let (lo, hi) = bounds(w);
                insert(&mut scene.wall_grid, lo, hi, scene.walls.len() as u32);
                scene.walls.push(Wall {
                    a: w[0],
                    b: w[1],
                    block: id,
                });
            }
            let (lo, hi) = bounds(&b.shape[0]);
            insert(&mut scene.block_grid, lo, hi, id);
            scene.blocks.push(Block {
                shape: b.shape,
                height: h.metres,
                guessed: h.known == Known::Guessed,
            });
        }
        for (i, t) in scene.trees.iter().enumerate() {
            let (x, y, r) = (f64::from(t.at.x), f64::from(t.at.y), t.crown_radius);
            insert(
                &mut scene.tree_grid,
                (x - r, y - r),
                (x + r, y + r),
                i as u32,
            );
        }
        scene
    }

    pub fn is_inside_building(&self, p: Point) -> bool {
        let key = (cell(p.x.into()), cell(p.y.into()));
        let near = self.block_grid.get(&key);
        near.into_iter()
            .flatten()
            .any(|&i| contains(&self.blocks[i as usize].shape, p))
    }

    /// Visits grid cells along a ray, nearest first, until `visit` (given the
    /// distance at which the cell begins) returns false.
    fn march(
        from: Point,
        dir: (f64, f64),
        reach: f64,
        mut visit: impl FnMut((i32, i32), f64) -> bool,
    ) {
        let (x, y) = (f64::from(from.x), f64::from(from.y));
        let mut key = (cell(x), cell(y));
        let axis = |pos: f64, d: f64, c: i32| -> (f64, f64) {
            if d.abs() < 1e-12 {
                (f64::INFINITY, f64::INFINITY)
            } else {
                let border = f64::from(if d > 0.0 { c + 1 } else { c }) * CELL_M;
                ((border - pos) / d, CELL_M / d.abs())
            }
        };
        let (mut next_x, step_x) = axis(x, dir.0, key.0);
        let (mut next_y, step_y) = axis(y, dir.1, key.1);
        let mut begin = 0.0;
        while begin <= reach && visit(key, begin) {
            if next_x < next_y {
                begin = next_x;
                next_x += step_x;
                key.0 += if dir.0 > 0.0 { 1 } else { -1 };
            } else {
                begin = next_y;
                next_y += step_y;
                key.1 += if dir.1 > 0.0 { 1 } else { -1 };
            }
        }
    }

    /// Exact blocked angle by buildings towards an azimuth, for a spot outside.
    pub fn building_skyline(&self, p: Point, azimuth: f64) -> Skyline {
        let dir = direction(azimuth);
        let mut best = Skyline::default();
        Self::march(p, dir, REACH_M, |key, begin| {
            if best.deg > 0.0 && angle(self.tallest - EYE_M, begin) <= best.deg {
                return false;
            }
            for &i in self.wall_grid.get(&key).into_iter().flatten() {
                let wall = &self.walls[i as usize];
                let block = &self.blocks[wall.block as usize];
                if let Some(d) = hit(p, dir, wall) {
                    let deg = angle(block.height - EYE_M, d);
                    if deg > best.deg {
                        best = Skyline {
                            deg,
                            guessed: block.guessed,
                        };
                    }
                }
            }
            true
        });
        best
    }

    /// Blocked angle by tree crowns. Sunlight that slips in under a crown is
    /// ignored.
    pub fn tree_skyline(&self, p: Point, azimuth: f64) -> f64 {
        let dir = direction(azimuth);
        let mut best: f64 = 0.0;
        Self::march(p, dir, REACH_M, |key, begin| {
            if best > 0.0 && angle(self.tallest_tree - EYE_M, begin) <= best {
                return false;
            }
            for &i in self.tree_grid.get(&key).into_iter().flatten() {
                let t = &self.trees[i as usize];
                let (dx, dy) = (f64::from(t.at.x - p.x), f64::from(t.at.y - p.y));
                if t.height <= EYE_M {
                    continue;
                }
                if dx.hypot(dy) <= t.crown_radius {
                    best = 90.0;
                    return false;
                }
                let along = dx * dir.0 + dy * dir.1;
                let aside = (dx * dir.1 - dy * dir.0).abs();
                if along > 0.0 && aside <= t.crown_radius {
                    best = best.max(angle(t.height - EYE_M, along));
                }
            }
            true
        });
        best
    }

    /// Distance to the first wall in a direction, up to `reach`.
    pub fn free_distance(&self, p: Point, dir: (f64, f64), reach: f64) -> f64 {
        let mut best = reach;
        Self::march(p, dir, reach, |key, begin| {
            if begin > best {
                return false;
            }
            for &i in self.wall_grid.get(&key).into_iter().flatten() {
                if let Some(d) = hit(p, dir, &self.walls[i as usize]) {
                    best = best.min(d);
                }
            }
            true
        });
        best
    }

    /// The stored form of everything above for one spot.
    pub fn sample(&self, at: Point, covered: bool) -> Sample {
        if covered || self.is_inside_building(at) {
            return Sample {
                at,
                buildings: Horizon::from_fn(|_| 90.0),
                trees: Horizon::default(),
                guessed: 0,
            };
        }
        let mut guessed = 0;
        let mut i = 0;
        let buildings = Horizon::from_fn(|azimuth| {
            let s = self.building_skyline(at, azimuth);
            guessed |= u64::from(s.guessed) << i;
            i += 1;
            s.deg
        });
        debug_assert_eq!(i, DIRECTIONS);
        Sample {
            at,
            buildings,
            trees: Horizon::from_fn(|azimuth| self.tree_skyline(at, azimuth)),
            guessed,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn square(x: f64, y: f64, size: f64) -> Polygon {
        let s = size;
        let ring = [(0.0, 0.0), (s, 0.0), (s, s), (0.0, s), (0.0, 0.0)];
        vec![ring.iter().map(|p| Point::new(x + p.0, y + p.1)).collect()]
    }

    fn scene(shapes: Vec<(Polygon, f64)>, trees: Vec<Tree>) -> Scene {
        let heights: Vec<Height> = shapes
            .iter()
            .map(|s| Height {
                metres: s.1,
                known: Known::Tagged,
            })
            .collect();
        let buildings = shapes
            .into_iter()
            .map(|s| Building {
                id: String::new(),
                shape: s.0,
                height: None,
                floors: None,
            })
            .collect();
        Scene::new(buildings, &heights, trees)
    }

    #[test]
    fn wall_ten_metres_south_and_ten_metres_up_blocks_45_degrees() {
        let s = scene(vec![(square(-50.0, -110.0, 100.0), 11.5)], vec![]);
        let p = Point::new(0.0, 0.0);
        assert!((s.building_skyline(p, 180.0).deg - 45.0).abs() < 0.01);
        assert_eq!(s.building_skyline(p, 0.0).deg, 0.0);
        assert!((s.free_distance(p, (0.0, -1.0), 50.0) - 10.0).abs() < 0.01);
        assert!(s.is_inside_building(Point::new(0.0, -20.0)));
        assert!(!s.is_inside_building(p));
    }

    #[test]
    fn a_tower_behind_a_low_house_still_counts() {
        let s = scene(
            vec![
                (square(-5.0, -20.0, 10.0), 4.0),
                (square(-10.0, -120.0, 20.0), 101.5),
            ],
            vec![],
        );
        let got = s.building_skyline(Point::new(0.0, 0.0), 180.0).deg;
        assert!((got - 45.0).abs() < 0.01, "{got}");
    }

    #[test]
    fn matches_brute_force_in_every_direction() {
        // Irregular town, compared with a plain loop over all walls.
        let shapes: Vec<_> = (0..60)
            .map(|i| {
                let k = f64::from(i);
                let (x, y) = ((k * 73.0) % 400.0 - 200.0, (k * 131.0) % 390.0 - 195.0);
                (square(x, y, 6.0 + k % 9.0), 5.0 + (k * 7.0) % 23.0)
            })
            .collect();
        let s = scene(shapes, vec![]);
        for p in [Point::new(0.5, 0.5), Point::new(-83.0, 41.0)] {
            for az in (0..360).step_by(7).map(f64::from) {
                let slow = s
                    .walls
                    .iter()
                    .filter_map(|w| {
                        let d = hit(p, direction(az), w).filter(|d| *d <= REACH_M)?;
                        Some(angle(s.blocks[w.block as usize].height - EYE_M, d))
                    })
                    .fold(0.0, f64::max);
                assert!((s.building_skyline(p, az).deg - slow).abs() < 1e-9);
            }
        }
    }

    #[test]
    fn trees_shade_their_foot_and_their_shadow() {
        let tree = Tree {
            at: Point::new(0.0, -10.0),
            height: 11.5,
            crown_radius: 3.0,
        };
        let s = scene(vec![], vec![tree]);
        assert_eq!(s.tree_skyline(Point::new(1.0, -9.0), 0.0), 90.0);
        assert!((s.tree_skyline(Point::new(0.0, 0.0), 180.0) - 45.0).abs() < 0.01);
        assert_eq!(s.tree_skyline(Point::new(0.0, 0.0), 90.0), 0.0);
    }
}
