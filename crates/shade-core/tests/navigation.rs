use shade_core::geo::{LatLon, Point, Projection, line_length, point_along};
use shade_core::navigate::{Event, Navigator};
use shade_core::pack::*;
use shade_core::route::*;
use shade_core::shade::Horizon;

const ORIGIN: LatLon = LatLon {
    lat: 38.71,
    lon: -9.137,
};
const DAY: f64 = 1_815_609_600.0; // 2027-07-15 00:00 UTC
const MORNING: f64 = DAY + 9.0 * 3600.0; // sun in the east
const AFTERNOON: f64 = DAY + 16.0 * 3600.0; // sun in the west

fn at(x: f64, y: f64) -> LatLon {
    Projection::new(ORIGIN).to_latlon(Point::new(x, y))
}

fn edge(a: u32, b: u32, line: &[(f64, f64)], blocked: fn(f64) -> bool) -> Edge {
    let line: Vec<Point> = line.iter().map(|p| Point::new(p.0, p.1)).collect();
    let length = line_length(&line);
    let count = (length / 5.0).ceil() as usize;
    let sample = |i: usize| Sample {
        at: point_along(&line, (i as f64 + 0.5) * length / count as f64).0,
        buildings: Horizon::from_fn(|az| if blocked(az) { 90.0 } else { 0.0 }),
        trees: Horizon::default(),
        guessed: 0,
    };
    let samples = (0..count).map(sample).collect();
    Edge {
        a,
        b,
        kind: WayKind::Footway,
        name: None,
        length,
        tracks: vec![Track {
            side: Side::Center,
            samples,
        }],
        line,
    }
}

/// A 100 m approach, then two ways of 300 and 340 m: the southern one is shady
/// in the morning, the northern one in the afternoon.
fn city() -> CityPack {
    CityPack {
        name: "test".into(),
        attribution: String::new(),
        projection: Projection::new(ORIGIN),
        node_count: 3,
        edges: vec![
            edge(0, 1, &[(-100.0, 0.0), (0.0, 0.0)], |_| false),
            edge(1, 2, &[(0.0, 0.0), (300.0, 0.0)], |az| az < 180.0),
            edge(
                1,
                2,
                &[(0.0, 0.0), (0.0, 20.0), (300.0, 20.0), (300.0, 0.0)],
                |az| az > 180.0,
            ),
        ],
        backdrop: Backdrop::default(),
    }
}

fn start(router: &Router, live: bool) -> Navigator {
    let prefs = Preferences::balance(0.5);
    Navigator::start(
        router,
        at(-100.0, 0.0),
        at(300.0, 0.0),
        MORNING,
        prefs,
        live,
    )
    .unwrap()
}

#[test]
fn after_a_long_stop_the_way_changes_only_in_live_mode() {
    let city = city();
    let router = Router::new(&city);
    for live in [true, false] {
        let mut nav = start(&router, live);
        assert_eq!(
            nav.update(&router, at(-50.0, 0.0), MORNING + 60.0),
            Ok(Event::Same)
        );
        assert!((nav.ahead(&router, MORNING + 60.0).unwrap().sun_m - 50.0).abs() < 1.0);

        // Same place, seven hours later.
        let event = nav.update(&router, at(-50.0, 0.0), AFTERNOON).unwrap();
        let ahead = nav.ahead(&router, AFTERNOON).unwrap();
        if live {
            assert_eq!(event, Event::BetterShade);
            assert!((ahead.length - 390.0).abs() < 1.0);
            assert!((ahead.sun_m - 50.0).abs() < 1.0);
        } else {
            assert_eq!(event, Event::Same);
            // The old way, but honestly shown as sunny.
            assert!((ahead.length - 350.0).abs() < 1.0);
            assert!((ahead.sun_m - 350.0).abs() < 1.0);
        }
    }
}

#[test]
fn leads_back_after_leaving_the_route_in_both_modes() {
    let city = city();
    let router = Router::new(&city);
    for live in [true, false] {
        let mut nav = start(&router, live);
        let event = nav.update(&router, at(200.0, 60.0), MORNING + 90.0);
        assert_eq!(event, Ok(Event::Strayed));
        assert!(nav.ahead(&router, MORNING + 90.0).unwrap().length < 260.0);
    }
}

#[test]
fn a_wide_square_is_not_a_wrong_turn() {
    let city = city();
    let router = Router::new(&city);
    let mut nav = start(&router, false);
    // 60 m from the route, but no street is closer.
    let event = nav.update(&router, at(-60.0, -60.0), MORNING + 60.0);
    assert_eq!(event, Ok(Event::Same));
}

#[test]
fn keeps_the_route_when_there_is_no_street_nearby() {
    let city = city();
    let router = Router::new(&city);
    let mut nav = start(&router, true);
    let lost = nav.update(&router, at(0.0, 900.0), MORNING + 90.0);
    assert_eq!(lost, Err(RouteError::TooFarFromStreets));
    assert_eq!(
        nav.update(&router, at(-80.0, 0.0), MORNING + 99.0),
        Ok(Event::Same)
    );
}

#[test]
fn walks_all_the_way_and_arrives_once() {
    let city = city();
    let router = Router::new(&city);
    let mut nav = start(&router, true);
    let mut left = f64::INFINITY;
    for i in 0..38 {
        let (x, now) = (-100.0 + f64::from(i) * 10.0, MORNING + f64::from(i) * 8.0);
        assert_eq!(nav.update(&router, at(x, 1.0), now), Ok(Event::Same), "{x}");
        let ahead = nav.ahead(&router, now).unwrap().length;
        assert!(ahead < left);
        left = ahead;
    }
    assert_eq!(
        nav.update(&router, at(290.0, 0.0), MORNING + 400.0),
        Ok(Event::Arrived)
    );
}

#[test]
fn moving_the_slider_changes_the_rest_of_the_way() {
    let city = city();
    let router = Router::new(&city);
    let mut nav = Navigator::start(
        &router,
        at(-100.0, 0.0),
        at(300.0, 0.0),
        AFTERNOON,
        Preferences::balance(0.0),
        true,
    )
    .unwrap();
    nav.update(&router, at(-40.0, 0.0), AFTERNOON).unwrap();
    assert!((nav.ahead(&router, AFTERNOON).unwrap().length - 340.0).abs() < 1.0);
    nav.set_preferences(&router, Preferences::balance(1.0), AFTERNOON)
        .unwrap();
    assert!((nav.ahead(&router, AFTERNOON).unwrap().length - 380.0).abs() < 1.0);
}

#[test]
fn maximum_accepts_any_length_for_less_sun() {
    let mut city = city();
    // 300 m of sun against 3 km of shade.
    city.edges[2] = edge(
        1,
        2,
        &[(0.0, 0.0), (0.0, 1400.0), (300.0, 1400.0), (300.0, 0.0)],
        |_| true,
    );
    let router = Router::new(&city);
    let go = |t| {
        let prefs = Preferences::balance(t);
        router
            .route(at(0.0, 0.0), at(300.0, 0.0), AFTERNOON, &prefs)
            .unwrap()
    };
    assert!((go(0.0).length - 300.0).abs() < 1.0);
    assert!((go(0.5).length - 300.0).abs() < 1.0);
    assert_eq!(go(1.0).sun_m, 0.0);
}
