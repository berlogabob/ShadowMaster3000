//! Numbers that tell whether the pack and the router are any good.

use crate::build::Built;
use shade_core::geo::{LatLon, Projection};
use shade_core::pack::CityPack;
use shade_core::route::{Preferences, Route, Router};
use shade_core::shade::Light;
use shade_core::sun::Sun;

/// Share of spots where the stored profile agrees with an exact calculation
/// for these sun positions (buildings only).
pub fn storage_accuracy(built: &Built, suns: &[Sun]) -> f64 {
    let (mut same, mut all) = (0u32, 0u32);
    let tracks = built.pack.edges.iter().flat_map(|e| &e.tracks);
    for s in tracks.flat_map(|t| &t.samples).step_by(7) {
        if built.scene.is_inside_building(s.at) {
            continue;
        }
        for sun in suns {
            let exact = built.scene.building_skyline(s.at, sun.azimuth).deg > sun.elevation;
            same += u32::from(exact == s.buildings.hides(*sun));
            all += 1;
        }
    }
    f64::from(same) / f64::from(all.max(1))
}

/// Share of all pavement metres per kind of light: building, tree, sun.
pub fn light_shares(pack: &CityPack, sun: Sun) -> [f64; 3] {
    let mut metres = [0.0; 3];
    for e in &pack.edges {
        for t in &e.tracks {
            let len = e.length / t.samples.len() as f64;
            for s in &t.samples {
                match s.light(sun) {
                    Light::Building => metres[0] += len,
                    Light::Tree => metres[1] += len,
                    Light::Sun => metres[2] += len,
                    Light::Night => {}
                }
            }
        }
    }
    let total: f64 = metres.iter().sum();
    metres.map(|m| if total > 0.0 { m / total } else { 0.0 })
}

/// Small repeatable random generator (SplitMix64), so results can be compared
/// between runs.
struct Random(u64);

impl Random {
    fn unit(&mut self) -> f64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        (z ^ (z >> 31)) as f64 / u64::MAX as f64
    }
}

/// Pairs of street corners 500 to 1500 m apart.
pub fn random_pairs(pack: &CityPack, count: usize) -> Vec<(LatLon, LatLon)> {
    let mut random = Random(2027);
    let projection: Projection = pack.projection;
    let mut pick = || {
        let i = (random.unit() * pack.edges.len() as f64) as usize;
        pack.edges[i.min(pack.edges.len() - 1)].line[0]
    };
    let mut pairs = Vec::new();
    // Small areas may not have enough such pairs, so do not try forever.
    for _ in 0..count * 1000 {
        if pairs.len() == count {
            break;
        }
        let (a, b) = (pick(), pick());
        if (500.0..=1500.0).contains(&a.distance(b)) {
            pairs.push((projection.to_latlon(a), projection.to_latlon(b)));
        }
    }
    pairs
}

/// Metres in full sun plus the light that comes through trees.
pub fn exposed_metres(route: &Route, prefs: &Preferences) -> f64 {
    route.sun_m + route.tree_m * prefs.tree_transmission
}

#[derive(Debug, Default)]
pub struct Comparison {
    pub pairs: usize,
    /// Medians over all pairs, as shares of the shortest route.
    pub less_sun: f64,
    pub longer: f64,
    /// Share of pairs where the shady route saves at least a quarter.
    pub clear_wins: f64,
    /// Median share of the shady route that depends on guessed heights.
    pub guessed: f64,
}

pub fn compare(
    router: &Router,
    pairs: &[(LatLon, LatLon)],
    depart: f64,
    prefs: &Preferences,
) -> Comparison {
    let (mut less_sun, mut longer, mut guessed) = (Vec::new(), Vec::new(), Vec::new());
    for &(a, b) in pairs {
        let short = router.route(a, b, depart, &Preferences::shortest());
        let shady = router.route(a, b, depart, prefs);
        let (Ok(short), Ok(shady)) = (short, shady) else {
            continue;
        };
        let sun = exposed_metres(&short, prefs);
        less_sun.push(if sun > 0.0 {
            1.0 - exposed_metres(&shady, prefs) / sun
        } else {
            0.0
        });
        longer.push(shady.length / short.length - 1.0);
        guessed.push(shady.guessed_m / shady.length);
    }
    let wins = less_sun.iter().filter(|s| **s >= 0.25).count();
    Comparison {
        pairs: less_sun.len(),
        clear_wins: wins as f64 / less_sun.len().max(1) as f64,
        less_sun: median(less_sun),
        longer: median(longer),
        guessed: median(guessed),
    }
}

fn median(mut values: Vec<f64>) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    values.sort_by(f64::total_cmp);
    let n = values.len();
    (values[(n - 1) / 2] + values[n / 2]) / 2.0
}
