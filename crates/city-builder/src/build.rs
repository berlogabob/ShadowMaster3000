//! Streets plus obstacles in, city pack out.

use crate::heights::{self, Known, Supplied};
use crate::input::{Input, Way};
use crate::scene::Scene;
use shade_core::geo::{Point, line_length, point_along};
use shade_core::pack::{Backdrop, CityPack, Edge, Side, Track, WayKind};
use std::collections::{BTreeMap, HashMap};

const SAMPLE_EVERY_M: f64 = 5.0;

pub struct Built {
    pub pack: CityPack,
    pub scene: Scene,
    pub height_sources: BTreeMap<Known, usize>,
    /// Streets cut off from the main network.
    pub dropped_edges: usize,
}

/// Distance from the street's centre line to each pavement, if it has two.
fn pavement_offset(kind: WayKind) -> Option<f64> {
    match kind {
        WayKind::Footway | WayKind::Crosswalk | WayKind::Steps => None,
        WayKind::MinorRoad | WayKind::Pedestrian => Some(3.5),
        WayKind::MediumRoad => Some(5.5),
        WayKind::MajorRoad => Some(8.0),
    }
}

pub fn build(input: Input, supplied: &Supplied) -> Built {
    let found = heights::resolve(&input.buildings, supplied);
    let mut height_sources = BTreeMap::new();
    for h in &found {
        *height_sources.entry(h.known).or_default() += 1;
    }
    let backdrop = Backdrop {
        buildings: input.buildings.iter().map(|b| b.shape.clone()).collect(),
        trees: (input.trees.iter())
            .map(|t| (t.at, t.crown_radius as f32))
            .collect(),
    };
    let scene = Scene::new(input.buildings, &found, input.trees);

    let usable: Vec<&Way> = input
        .ways
        .iter()
        .filter(|w| w.line.len() >= 2 && line_length(&w.line) > 0.05)
        .collect();
    let (nodes, main) = main_network(&usable);
    let mut ids: HashMap<usize, u32> = HashMap::new();
    let mut edges = Vec::new();
    for (way, &(a, b)) in usable.iter().zip(&nodes) {
        if !main[a] {
            continue;
        }
        let mut id = |n: usize| {
            let next = ids.len() as u32;
            *ids.entry(n).or_insert(next)
        };
        let length = line_length(&way.line);
        edges.push(Edge {
            a: id(a),
            b: id(b),
            kind: way.kind,
            name: way.name.clone(),
            line: way.line.clone(),
            length,
            tracks: tracks(way, length, &scene),
        });
    }
    Built {
        dropped_edges: usable.len() - edges.len(),
        pack: CityPack {
            name: input.city.name,
            attribution: input.city.attribution,
            projection: input.projection,
            node_count: ids.len() as u32,
            edges,
            backdrop,
        },
        scene,
        height_sources,
    }
}

/// End nodes of every street, and which nodes belong to the largest
/// connected network.
fn main_network(ways: &[&Way]) -> (Vec<(usize, usize)>, Vec<bool>) {
    fn root(parent: &mut [usize], mut n: usize) -> usize {
        while parent[n] != n {
            parent[n] = parent[parent[n]];
            n = parent[n];
        }
        n
    }
    let mut ids: HashMap<&str, usize> = HashMap::new();
    let mut parent = Vec::new();
    let mut ends = Vec::new();
    for w in ways {
        let mut id = |name| {
            *ids.entry(name).or_insert_with(|| {
                parent.push(parent.len());
                parent.len() - 1
            })
        };
        let (a, b) = (id(w.from.as_str()), id(w.to.as_str()));
        ends.push((a, b));
        let (ra, rb) = (root(&mut parent, a), root(&mut parent, b));
        parent[ra] = rb;
    }
    let mut size = vec![0; parent.len()];
    for &(a, _) in &ends {
        size[root(&mut parent, a)] += 1;
    }
    let largest = (0..size.len()).max_by_key(|&i| size[i]);
    let main = (0..parent.len())
        .map(|n| Some(root(&mut parent, n)) == largest)
        .collect();
    (ends, main)
}

fn tracks(way: &Way, length: f64, scene: &Scene) -> Vec<Track> {
    let count = (length / SAMPLE_EVERY_M).ceil() as usize;
    let middles = (0..count).map(|i| (i as f64 + 0.5) * length / count as f64);
    let track = |side: Side, offset: f64| Track {
        side,
        samples: middles
            .clone()
            .map(|at| {
                let (centre, dir) = point_along(&way.line, at);
                // Pointing left or right of the walking direction.
                let out = if side == Side::Left {
                    (-dir.1, dir.0)
                } else {
                    (dir.1, -dir.0)
                };
                let spot = beside(centre, out, offset, scene);
                scene.sample(spot, way.covered)
            })
            .collect(),
    };
    match pavement_offset(way.kind) {
        None => vec![track(Side::Center, 0.0)],
        Some(offset) => vec![track(Side::Left, offset), track(Side::Right, offset)],
    }
}

/// Moves a spot sideways, but never into or through a wall: in a narrow lane
/// the pavement is closer to the middle.
fn beside(centre: Point, out: (f64, f64), offset: f64, scene: &Scene) -> Point {
    if offset == 0.0 || scene.is_inside_building(centre) {
        return centre;
    }
    let free = scene.free_distance(centre, out, offset + 1.0);
    let offset = offset.min((free - 0.7).max(free / 2.0));
    Point::new(
        f64::from(centre.x) + out.0 * offset,
        f64::from(centre.y) + out.1 * offset,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::input::{Building, City};
    use shade_core::geo::LatLon;
    use shade_core::route::{Preferences, Router};

    fn way(from: &str, to: &str, line: &[(f64, f64)]) -> Way {
        Way {
            from: from.into(),
            to: to.into(),
            kind: WayKind::MinorRoad,
            name: Some("Rua".into()),
            covered: false,
            line: line.iter().map(|p| Point::new(p.0, p.1)).collect(),
        }
    }

    /// A 200 m street running east with a long house on its south side.
    fn town() -> Input {
        let city = City {
            name: "Test".into(),
            bbox: [-9.14, 38.70, -9.13, 38.72],
            attribution: String::new(),
        };
        let house = [
            (0.0, -5.0),
            (200.0, -5.0),
            (200.0, -15.0),
            (0.0, -15.0),
            (0.0, -5.0),
        ];
        Input {
            projection: city.projection(),
            city,
            buildings: vec![Building {
                id: "h".into(),
                shape: vec![house.iter().map(|p| Point::new(p.0, p.1)).collect()],
                height: Some(15.0),
                floors: None,
            }],
            trees: vec![],
            ways: vec![
                way("a", "b", &[(0.0, 0.0), (100.0, 0.0)]),
                way("b", "c", &[(100.0, 0.0), (200.0, 0.0)]),
                way("x", "y", &[(0.0, 500.0), (50.0, 500.0)]),
            ],
        }
    }

    #[test]
    fn walker_is_sent_along_the_shaded_pavement() {
        let built = build(town(), &Supplied::new());
        assert_eq!((built.pack.edges.len(), built.dropped_edges), (2, 1));
        let pack = CityPack::from_bytes(&built.pack.to_bytes()).unwrap();

        let at = |x, y| -> LatLon { pack.projection.to_latlon(Point::new(x, y)) };
        // 2027-07-15 12:35 UTC: sun in the south, about 72° high. The house
        // shades about 4 m of ground, so only the southern pavement.
        let noon = 1_815_609_600.0 + 12.6 * 3600.0;
        let route = Router::new(&pack)
            .route(at(5.0, 0.0), at(195.0, 0.0), noon, &Preferences::shady(1.5))
            .unwrap();
        assert_eq!(route.steps.len(), 1);
        assert_eq!(route.steps[0].side, Side::Right);
        assert!(route.sun_m < 1.0, "{} m in the sun", route.sun_m);
        assert!(route.stretches[3].from.y < -2.0);
    }

    #[test]
    fn pavement_never_ends_up_inside_a_house() {
        let mut input = town();
        // Now the lane is only 2 m wide to the south.
        for p in &mut input.buildings[0].shape[0] {
            p.y += 4.0;
        }
        let built = build(input, &Supplied::new());
        for s in &built.pack.edges[0].tracks[1].samples {
            assert!(s.at.y > -1.0 && s.at.y < 0.0);
        }
    }
}
