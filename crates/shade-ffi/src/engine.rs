//! The commands the app can send. Places are `[x, y]` in metres on the city's
//! local plane, moments are Unix seconds.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use shade_core::geo::{LatLon, Point, point_along};
use shade_core::navigate::{Event, Navigator};
use shade_core::pack::{CityPack, Side, WayKind};
use shade_core::route::{Preferences, Route, RouteError, Router};
use shade_core::shade::Light;
use shade_core::sun::Sun;

type Xy = [f64; 2];

#[derive(Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
enum Command {
    /// Everything that never changes: shapes to draw and the map's origin.
    City,
    /// The light on every pavement stretch, in the order `city` listed them.
    Light {
        at: f64,
    },
    /// The shortest and the shady way, for looking before walking.
    Plan {
        from: Xy,
        to: Xy,
        at: f64,
        balance: f64,
    },
    Start {
        from: Xy,
        to: Xy,
        at: f64,
        balance: f64,
        live: bool,
    },
    Update {
        here: Xy,
        at: f64,
    },
    /// Slider or checkbox moved while walking.
    Adjust {
        at: f64,
        balance: f64,
        live: bool,
    },
    Stop,
}

pub struct Engine {
    pack: CityPack,
    navigator: Option<Navigator>,
}

#[derive(Serialize)]
struct StepOut<'a> {
    name: Option<&'a str>,
    kind: &'static str,
    side: &'static str,
    length: f64,
}

fn round(v: f32) -> f64 {
    (f64::from(v) * 10.0).round() / 10.0
}

fn letter(light: Light) -> char {
    match light {
        Light::Sun => 'S',
        Light::Tree => 'T',
        Light::Building => 'B',
        Light::Night => 'N',
    }
}

fn kind(kind: WayKind) -> &'static str {
    match kind {
        WayKind::Footway => "footway",
        WayKind::Crosswalk => "crosswalk",
        WayKind::Steps => "steps",
        WayKind::Pedestrian => "pedestrian",
        WayKind::MinorRoad | WayKind::MediumRoad | WayKind::MajorRoad => "road",
    }
}

fn side(side: Side) -> &'static str {
    match side {
        Side::Left => "left",
        Side::Right => "right",
        Side::Center => "center",
    }
}

fn error_code(e: &RouteError) -> &'static str {
    match e {
        RouteError::TooFarFromStreets => "too_far",
        RouteError::NoPath => "no_path",
        RouteError::BadPreferences => "bad_request",
    }
}

fn route(r: &Route) -> Value {
    let points = |s: &shade_core::route::Stretch| [s.from.x, s.from.y, s.to.x, s.to.y].map(round);
    let steps: Vec<StepOut> = r
        .steps
        .iter()
        .map(|s| StepOut {
            name: s.name.as_deref(),
            kind: kind(s.kind),
            side: side(s.side),
            length: s.length,
        })
        .collect();
    json!({
        "length": r.length,
        "seconds": r.seconds,
        "sun": r.sun_m,
        "tree": r.tree_m,
        "building": r.building_m,
        "longest_sun": r.longest_sun_m,
        "guessed": r.guessed_m,
        "lines": r.stretches.iter().flat_map(points).collect::<Vec<f64>>(),
        "light": r.stretches.iter().map(|s| letter(s.light)).collect::<String>(),
        "steps": steps,
    })
}

impl Engine {
    pub fn open(bytes: &[u8]) -> Result<Engine, String> {
        let pack = CityPack::from_bytes(bytes).map_err(|e| e.to_string())?;
        Ok(Engine {
            pack,
            navigator: None,
        })
    }

    /// Always answers with JSON; failures look like `{"error": "code"}`.
    pub fn call(&mut self, request: &str) -> String {
        let answer = match serde_json::from_str(request) {
            Ok(command) => self
                .run(command)
                .unwrap_or_else(|e| json!({ "error": error_code(&e) })),
            Err(e) => json!({ "error": "bad_request", "detail": e.to_string() }),
        };
        answer.to_string()
    }

    fn place(&self, p: Xy) -> LatLon {
        self.pack.projection.to_latlon(Point::new(p[0], p[1]))
    }

    fn run(&mut self, command: Command) -> Result<Value, RouteError> {
        Ok(match command {
            Command::City => self.city(),
            Command::Light { at } => {
                let sun = Sun::at(at, self.pack.projection.origin);
                let tracks = self.pack.edges.iter().flat_map(|e| &e.tracks);
                let samples = tracks.flat_map(|t| &t.samples);
                json!({
                    "light": samples.map(|s| letter(s.light(sun))).collect::<String>(),
                    "sun_elevation": sun.elevation,
                    "sun_azimuth": sun.azimuth,
                })
            }
            Command::Plan {
                from,
                to,
                at,
                balance,
            } => {
                let router = Router::new(&self.pack);
                let (from, to) = (self.place(from), self.place(to));
                let short = router.route(from, to, at, &Preferences::balance(0.0))?;
                let shady = router.route(from, to, at, &Preferences::balance(balance))?;
                json!({ "short": route(&short), "shady": route(&shady) })
            }
            Command::Start {
                from,
                to,
                at,
                balance,
                live,
            } => {
                let router = Router::new(&self.pack);
                let (from, to) = (self.place(from), self.place(to));
                let prefs = Preferences::balance(balance);
                let nav = Navigator::start(&router, from, to, at, prefs, live)?;
                let ahead = nav.ahead(&router, at)?;
                self.navigator = Some(nav);
                json!({ "event": "same", "ahead": route(&ahead) })
            }
            Command::Update { here, at } => {
                let here = self.place(here);
                let Some(nav) = &mut self.navigator else {
                    return Ok(json!({ "error": "not_walking" }));
                };
                let router = Router::new(&self.pack);
                let event = match nav.update(&router, here, at)? {
                    Event::Same => "same",
                    Event::BetterShade => "better_shade",
                    Event::Strayed => "strayed",
                    Event::Arrived => "arrived",
                };
                json!({ "event": event, "ahead": route(&nav.ahead(&router, at)?) })
            }
            Command::Adjust { at, balance, live } => {
                let Some(nav) = &mut self.navigator else {
                    return Ok(json!({ "error": "not_walking" }));
                };
                let router = Router::new(&self.pack);
                nav.set_preferences(&router, Preferences::balance(balance), at)?;
                nav.live = live;
                json!({ "event": "same", "ahead": route(&nav.ahead(&router, at)?) })
            }
            Command::Stop => {
                self.navigator = None;
                json!({})
            }
        })
    }

    fn city(&self) -> Value {
        let pack = &self.pack;
        let origin = pack.projection.origin;
        // The projection is linear, so one far point gives the app its scale.
        let one = pack.projection.to_local(LatLon {
            lat: origin.lat + 1.0,
            lon: origin.lon + 1.0,
        });
        let flat = |ring: &Vec<Point>| -> Vec<f64> {
            ring.iter().flat_map(|p| [round(p.x), round(p.y)]).collect()
        };
        let buildings: Vec<Vec<Vec<f64>>> = (pack.backdrop.buildings.iter())
            .map(|rings| rings.iter().map(flat).collect())
            .collect();
        let trees: Vec<f64> = (pack.backdrop.trees.iter())
            .flat_map(|(p, r)| [round(p.x), round(p.y), round(*r)])
            .collect();
        let mut lines = Vec::new();
        for e in &pack.edges {
            for t in &e.tracks {
                let step = e.length / t.samples.len() as f64;
                for (i, s) in t.samples.iter().enumerate() {
                    let (_, dir) = point_along(&e.line, (i as f64 + 0.5) * step);
                    let half = ((dir.0 * step / 2.0) as f32, (dir.1 * step / 2.0) as f32);
                    lines.extend(
                        [
                            s.at.x - half.0,
                            s.at.y - half.1,
                            s.at.x + half.0,
                            s.at.y + half.1,
                        ]
                        .map(round),
                    );
                }
            }
        }
        json!({
            "name": pack.name,
            "attribution": pack.attribution,
            "origin": [origin.lat, origin.lon],
            "metres_per_degree": [one.y, one.x],
            "buildings": buildings,
            "trees": trees,
            "lines": lines,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use shade_core::geo::Projection;
    use shade_core::pack::{Backdrop, Edge, Sample, Track};
    use shade_core::shade::Horizon;

    fn engine() -> Engine {
        let line = vec![Point::new(0.0, 0.0), Point::new(100.0, 0.0)];
        let sample = |i: u8| Sample {
            at: Point::new(f64::from(i) * 5.0 + 2.5, 0.0),
            buildings: Horizon::from_fn(|_| if i < 10 { 90.0 } else { 0.0 }),
            trees: Horizon::default(),
            guessed: 0,
        };
        let pack = CityPack {
            name: "Test".into(),
            attribution: "nobody".into(),
            projection: Projection::new(LatLon {
                lat: 38.71,
                lon: -9.137,
            }),
            node_count: 2,
            edges: vec![Edge {
                a: 0,
                b: 1,
                kind: WayKind::Footway,
                name: Some("Rua \"A\"".into()),
                line,
                length: 100.0,
                tracks: vec![Track {
                    side: Side::Center,
                    samples: (0..20).map(sample).collect(),
                }],
            }],
            backdrop: Backdrop::default(),
        };
        Engine::open(&pack.to_bytes()).unwrap()
    }

    fn ask(e: &mut Engine, request: Value) -> Value {
        serde_json::from_str(&e.call(&request.to_string())).unwrap()
    }

    const NOON: f64 = 1_815_609_600.0 + 12.5 * 3600.0;

    #[test]
    fn a_whole_walk_over_json() {
        let e = &mut engine();
        let city = ask(e, json!({"cmd": "city"}));
        assert_eq!(city["lines"].as_array().unwrap().len(), 20 * 4);
        let light = ask(e, json!({"cmd": "light", "at": NOON}));
        assert_eq!(light["light"], "BBBBBBBBBBSSSSSSSSSS");

        let (a, b) = ([0.0, 0.0], [100.0, 0.0]);
        let plan = ask(
            e,
            json!({"cmd": "plan", "from": a, "to": b, "at": NOON, "balance": 1}),
        );
        assert_eq!(plan["shady"]["steps"][0]["name"], "Rua \"A\"");
        assert!((plan["shady"]["sun"].as_f64().unwrap() - 50.0).abs() < 0.5);

        let update = json!({"cmd": "update", "here": [40.0, 1.0], "at": NOON});
        assert_eq!(ask(e, update.clone())["error"], "not_walking");
        ask(
            e,
            json!({"cmd": "start", "from": a, "to": b, "at": NOON, "balance": 0.5, "live": true}),
        );
        let now = ask(e, update);
        assert_eq!(now["event"], "same");
        assert!((now["ahead"]["length"].as_f64().unwrap() - 60.0).abs() < 0.5);
        let done = ask(e, json!({"cmd": "update", "here": [95.0, 0.0], "at": NOON}));
        assert_eq!(done["event"], "arrived");
    }

    #[test]
    fn bad_input_is_an_answer_not_a_crash() {
        let e = &mut engine();
        assert_eq!(ask(e, json!({"cmd": "dance"}))["error"], "bad_request");
        let far = json!({
            "cmd": "plan", "from": [0, 0], "to": [9000, 0], "at": NOON, "balance": 0.5
        });
        assert_eq!(ask(e, far)["error"], "too_far");
        assert!(Engine::open(b"nonsense").is_err());
    }
}
