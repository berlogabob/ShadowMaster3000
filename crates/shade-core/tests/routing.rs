use shade_core::geo::{LatLon, Point, Projection, line_length};
use shade_core::pack::*;
use shade_core::route::*;
use shade_core::shade::Horizon;

const ORIGIN: LatLon = LatLon {
    lat: 38.71,
    lon: -9.137,
};
/// 2027-07-15 12:30 UTC, sun high in the south.
const NOON: f64 = 1_815_609_600.0 + 12.5 * 3600.0;
const MIDNIGHT: f64 = 1_815_609_600.0;

fn track(side: Side, n: usize, shaded: bool) -> Track {
    let h = Horizon::from_fn(|_| if shaded { 90.0 } else { 0.0 });
    let sample = Sample {
        at: Point::default(),
        buildings: h,
        trees: Horizon::default(),
        guessed: 0,
    };
    Track {
        side,
        samples: vec![sample; n],
    }
}

fn edge(a: u32, b: u32, line: &[(f64, f64)], sides: &[(Side, bool)]) -> Edge {
    let line: Vec<Point> = line.iter().map(|p| Point::new(p.0, p.1)).collect();
    let length = line_length(&line);
    let n = (length / 5.0).ceil() as usize;
    Edge {
        a,
        b,
        kind: WayKind::MinorRoad,
        name: None,
        line,
        length,
        tracks: sides.iter().map(|s| track(s.0, n, s.1)).collect(),
    }
}

fn pack(node_count: u32, edges: Vec<Edge>) -> CityPack {
    CityPack {
        name: "test".into(),
        attribution: "none".into(),
        projection: Projection::new(ORIGIN),
        node_count,
        edges,
        backdrop: Backdrop::default(),
    }
}

fn at(x: f64, y: f64) -> LatLon {
    Projection::new(ORIGIN).to_latlon(Point::new(x, y))
}

/// Straight sunny street of 300 m and a shaded detour of 300 + 2 * `detour`.
fn detour_city(detour: f64) -> CityPack {
    use Side::Center;
    pack(
        2,
        vec![
            edge(0, 1, &[(0.0, 0.0), (300.0, 0.0)], &[(Center, false)]),
            edge(
                0,
                1,
                &[(0.0, 0.0), (0.0, detour), (300.0, detour), (300.0, 0.0)],
                &[(Center, true)],
            ),
        ],
    )
}

fn go(p: &CityPack, time: f64, prefs: &Preferences) -> Route {
    Router::new(p)
        .route(at(0.0, 0.0), at(300.0, 0.0), time, prefs)
        .unwrap()
}

#[test]
fn takes_a_shaded_detour_only_when_it_is_worth_it() {
    let near = detour_city(40.0);
    let shortest = go(&near, NOON, &Preferences::shortest());
    assert!((shortest.length - 300.0).abs() < 1.0);
    assert!((shortest.sun_m - 300.0).abs() < 1.0);
    let shady = go(&near, NOON, &Preferences::shady(1.5));
    assert!((shady.length - 380.0).abs() < 1.0);
    assert_eq!(shady.sun_m, 0.0);

    let far = go(&detour_city(200.0), NOON, &Preferences::shady(1.5));
    assert!((far.length - 300.0).abs() < 1.0);
}

#[test]
fn long_exposure_tips_the_balance() {
    // 300 sunny metres cost 450, the detour 460. The long-sun penalty adds 37.
    let city = detour_city(80.0);
    let mut prefs = Preferences::shady(1.5);
    assert_eq!(go(&city, NOON, &prefs).sun_m, 0.0);
    prefs.long_sun_extra = 0.0;
    assert!(go(&city, NOON, &prefs).sun_m > 299.0);
}

#[test]
fn night_routes_are_simply_short() {
    let r = go(&detour_city(40.0), MIDNIGHT, &Preferences::shady(3.0));
    assert!((r.length - 300.0).abs() < 1.0);
    assert_eq!((r.sun_m, r.longest_sun_m), (0.0, 0.0));
}

#[test]
fn picks_the_shaded_pavement_in_both_directions() {
    use Side::{Left, Right};
    let city = pack(
        2,
        vec![edge(
            0,
            1,
            &[(0.0, 0.0), (300.0, 0.0)],
            &[(Left, false), (Right, true)],
        )],
    );
    let router = Router::new(&city);
    let prefs = Preferences::shady(1.5);
    let there = router
        .route(at(20.0, 0.0), at(280.0, 0.0), NOON, &prefs)
        .unwrap();
    let back = router
        .route(at(280.0, 0.0), at(20.0, 0.0), NOON, &prefs)
        .unwrap();
    assert_eq!((there.sun_m, there.steps[0].side), (0.0, Right));
    assert_eq!((back.sun_m, back.steps[0].side), (0.0, Left));
    assert!((there.length - 260.0).abs() < 1.0 && (back.length - 260.0).abs() < 1.0);
}

#[test]
fn does_not_zigzag_across_the_street_for_a_little_shade() {
    use Side::{Left, Right};
    // Shade swaps sides for one 15 m block; crossing twice costs 20.
    let city = pack(
        4,
        vec![
            edge(
                0,
                1,
                &[(0.0, 0.0), (100.0, 0.0)],
                &[(Left, true), (Right, false)],
            ),
            edge(
                1,
                2,
                &[(100.0, 0.0), (115.0, 0.0)],
                &[(Left, false), (Right, true)],
            ),
            edge(
                2,
                3,
                &[(115.0, 0.0), (300.0, 0.0)],
                &[(Left, true), (Right, false)],
            ),
        ],
    );
    let r = go(&city, NOON, &Preferences::shady(1.5));
    assert!((r.sun_m - 15.0).abs() < 0.5, "{}", r.sun_m);
    assert_eq!(r.steps.len(), 1);
}

#[test]
fn errors_instead_of_guessing() {
    use Side::Center;
    let city = pack(
        4,
        vec![
            edge(0, 1, &[(0.0, 0.0), (50.0, 0.0)], &[(Center, true)]),
            edge(2, 3, &[(1000.0, 0.0), (1050.0, 0.0)], &[(Center, true)]),
        ],
    );
    let r = Router::new(&city);
    let p = Preferences::shady(1.5);
    let err = |to, p: &Preferences| r.route(at(0.0, 0.0), to, NOON, p).unwrap_err();
    assert_eq!(err(at(1020.0, 0.0), &p), RouteError::NoPath);
    assert_eq!(err(at(500.0, 500.0), &p), RouteError::TooFarFromStreets);
    let bad = Preferences {
        sun_factor: f64::NAN,
        ..p
    };
    assert_eq!(err(at(20.0, 0.0), &bad), RouteError::BadPreferences);
}

#[test]
fn pack_round_trips_and_rejects_damage() {
    let city = detour_city(40.0);
    let bytes = city.to_bytes();
    let read = CityPack::from_bytes(&bytes).unwrap();
    assert_eq!(read.to_bytes(), bytes);

    let err = |b: &[u8]| CityPack::from_bytes(b).unwrap_err();
    assert_eq!(err(b"hello"), PackError::NotAPack);
    assert_eq!(
        err(&bytes[..bytes.len() / 2]),
        PackError::Corrupt("contents")
    );
    let mut newer = bytes.clone();
    newer[4] = 9;
    assert_eq!(err(&newer), PackError::UnsupportedVersion(9));
    let mut broken = city;
    broken.edges[0].b = 77;
    assert_eq!(
        err(&broken.to_bytes()),
        PackError::Corrupt("edge without a node")
    );
}
