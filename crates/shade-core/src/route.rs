//! Shade-aware walking routes.
//!
//! The search runs over (edge, direction, pavement side), because the two
//! sides of one street can differ completely. The light on every stretch is
//! taken for the minute the walker gets there. Each search state keeps only its
//! cheapest arrival, so with moving sun and the long-exposure penalty the
//! result is very good rather than provably optimal.

use crate::geo::{LatLon, Point, point_along, project_onto};
use crate::pack::{CityPack, Edge, Side, WayKind};
use crate::shade::Light;
use crate::sun::Sun;
use std::cmp::Ordering;
use std::collections::BinaryHeap;

#[derive(Clone, Copy, Debug)]
pub struct Preferences {
    /// How many shaded metres one sunny metre is worth. 1 ignores the sun.
    pub sun_factor: f64,
    /// Sunny stretches longer than this cost more...
    pub long_sun_m: f64,
    /// ...by this share of the normal sun cost.
    pub long_sun_extra: f64,
    /// Share of sun that passes through a crown. 1 ignores trees.
    pub tree_transmission: f64,
    /// Cost multiplier for steps. 1 treats them as a flat path.
    pub steps_factor: f64,
}

impl Preferences {
    /// The shortest walk. The tiny sun weight only picks the shadier pavement
    /// where both are equally short.
    pub fn shortest() -> Self {
        Self::shady(1.01)
    }

    /// The app's slider: 0 is the shortest walk, 0.5 a normal shady one, 1 as
    /// little sun as possible, however long the walk gets.
    pub fn balance(position: f64) -> Self {
        let t = position.clamp(0.0, 1.0);
        if t == 0.0 {
            return Self::shortest();
        }
        // Real streets react most to factors from 1 to about 20, so most of
        // the slider covers those.
        const NORMAL: f64 = 3.0;
        // Measured in Lisbon: more than 50 saves no further sun, it only
        // sends people round a block to avoid a metre or two.
        const MAX: f64 = 50.0;
        let factor = if t <= 0.5 {
            1.0 + (NORMAL - 1.0) * 2.0 * t
        } else {
            NORMAL * (MAX / NORMAL).powf((2.0 * t - 1.0).powi(2))
        };
        let usual = Self::shady(factor.max(1.01));
        Self {
            // Towards the maximum any shade counts as shade. Otherwise people
            // would be sent far around a park to walk between houses.
            tree_transmission: usual.tree_transmission * (2.0 - 2.0 * t).min(1.0),
            ..usual
        }
    }

    /// Costs per metre must stay positive, or the search breaks.
    fn check(&self) -> Result<(), RouteError> {
        let at_least = |v: f64, min: f64| v >= min && v.is_finite();
        let ok = at_least(self.sun_factor, 1.0)
            && at_least(self.steps_factor, 1.0)
            && at_least(self.long_sun_extra, 0.0)
            && (0.0..=1.0).contains(&self.tree_transmission);
        ok.then_some(()).ok_or(RouteError::BadPreferences)
    }

    pub fn shady(sun_factor: f64) -> Self {
        Self {
            sun_factor,
            long_sun_m: 150.0,
            long_sun_extra: 0.5,
            tree_transmission: 0.25,
            steps_factor: 1.0,
        }
    }
}

#[derive(Debug, PartialEq, Eq)]
pub enum RouteError {
    /// No walkable street close to the start or the destination.
    TooFarFromStreets,
    NoPath,
    /// A preference is out of range.
    BadPreferences,
}

impl std::fmt::Display for RouteError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            RouteError::TooFarFromStreets => "no walkable street within 150 m of a given point",
            RouteError::NoPath => "there is no walking connection between these points",
            RouteError::BadPreferences => "route preferences are out of range",
        })
    }
}

impl std::error::Error for RouteError {}

/// A stretch of a route with one kind of light.
#[derive(Clone, Debug)]
pub struct Stretch {
    pub from: Point,
    pub to: Point,
    pub length: f64,
    pub light: Light,
    /// The light here depends on a building whose height is a guess.
    pub guessed: bool,
}

/// One street of the route.
#[derive(Clone, Debug, PartialEq)]
pub struct Step {
    pub name: Option<String>,
    pub kind: WayKind,
    /// Pavement side in walking direction.
    pub side: Side,
    pub length: f64,
}

#[derive(Clone, Debug, Default)]
pub struct Route {
    /// What the search minimised: metres, with sun and crossings added.
    pub cost: f64,
    pub length: f64,
    pub seconds: f64,
    pub sun_m: f64,
    pub tree_m: f64,
    pub building_m: f64,
    /// Longest walk in the sun without a break.
    pub longest_sun_m: f64,
    pub guessed_m: f64,
    pub steps: Vec<Step>,
    pub stretches: Vec<Stretch>,
    legs: Vec<Leg>,
}

/// One edge of a route, kept so the rest of it can be priced again later.
#[derive(Clone, Copy, Debug)]
struct Leg {
    lane: Lane,
    /// Metres from node `a` of the edge, low to high.
    span: (f64, f64),
}

/// Where on a route a walker is.
#[derive(Clone, Copy, Debug)]
pub struct OnRoute {
    /// Metres between the walker and the route.
    pub off: f64,
    /// Metres of the route already walked.
    pub walked: f64,
}

const SNAP_LIMIT_M: f64 = 150.0;
const SUN_TABLE_MINUTES: usize = 6 * 60;

pub struct Router<'a> {
    pack: &'a CityPack,
    /// Directed edges leaving each node.
    leaving: Vec<Vec<Directed>>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Directed {
    edge: u32,
    reverse: bool,
}

/// A directed edge plus one of its tracks (an edge has at most two).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Lane {
    dir: Directed,
    track: u8,
}

impl Lane {
    fn index(self) -> usize {
        self.dir.edge as usize * 4 + usize::from(self.dir.reverse) * 2 + usize::from(self.track)
    }

    fn from_index(i: usize) -> Lane {
        Lane {
            dir: Directed {
                edge: (i / 4) as u32,
                reverse: i & 2 != 0,
            },
            track: (i & 1) as u8,
        }
    }
}

#[derive(Clone, Copy, Debug, Default)]
struct Progress {
    cost: f64,
    seconds: f64,
    sun_streak: f64,
}

#[derive(Clone, Copy)]
struct Label {
    done: Progress,
    came_from: Option<usize>,
}

struct Queued {
    cost: f64,
    lane: usize,
}

impl PartialEq for Queued {
    fn eq(&self, other: &Self) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}
impl Eq for Queued {}
impl PartialOrd for Queued {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Queued {
    fn cmp(&self, other: &Self) -> Ordering {
        // Reversed: BinaryHeap pops the largest, we need the cheapest.
        other
            .cost
            .total_cmp(&self.cost)
            .then(other.lane.cmp(&self.lane))
    }
}

struct Trip<'p> {
    prefs: &'p Preferences,
    /// Sun position for each minute after departure.
    suns: Vec<Sun>,
}

impl Trip<'_> {
    fn sun(&self, seconds: f64) -> Sun {
        self.suns[((seconds / 60.0) as usize).min(self.suns.len() - 1)]
    }
}

#[derive(Clone, Copy)]
struct Place {
    edge: u32,
    at: f64,
    /// Pavement the walker is on, if known.
    track: Option<u8>,
}

impl<'a> Router<'a> {
    pub fn new(pack: &'a CityPack) -> Self {
        let mut leaving = vec![Vec::new(); pack.node_count as usize];
        for (i, e) in pack.edges.iter().enumerate() {
            let edge = i as u32;
            leaving[e.a as usize].push(Directed {
                edge,
                reverse: false,
            });
            leaving[e.b as usize].push(Directed {
                edge,
                reverse: true,
            });
        }
        Self { pack, leaving }
    }

    pub fn route(
        &self,
        from: LatLon,
        to: LatLon,
        depart_unix: f64,
        prefs: &Preferences,
    ) -> Result<Route, RouteError> {
        let start = self.snap(from)?;
        self.route_from(start, to, depart_unix, prefs)
    }

    /// The best way from a spot on an earlier route to the destination.
    pub fn route_onwards(
        &self,
        route: &Route,
        walked: f64,
        to: LatLon,
        now_unix: f64,
        prefs: &Preferences,
    ) -> Result<Route, RouteError> {
        let (n, at) = Self::leg_at(route, walked).ok_or(RouteError::NoPath)?;
        let lane = route.legs[n].lane;
        let start = Place {
            edge: lane.dir.edge,
            at,
            track: Some(lane.track),
        };
        self.route_from(start, to, now_unix, prefs)
    }

    /// The rest of a route as it will be when walked from now on.
    pub fn remaining(
        &self,
        route: &Route,
        walked: f64,
        now_unix: f64,
        prefs: &Preferences,
    ) -> Result<Route, RouteError> {
        prefs.check()?;
        let (n, at) = Self::leg_at(route, walked).ok_or(RouteError::NoPath)?;
        let mut legs = route.legs[n..].to_vec();
        if legs[0].lane.dir.reverse {
            legs[0].span.1 = at;
        } else {
            legs[0].span.0 = at;
        }
        Ok(self.describe(&legs, &self.trip(now_unix, prefs)))
    }

    /// Finds the walker on the route. Only places from `walked` minus a little
    /// up to `ahead` metres further count, so a route that passes the same
    /// corner twice does not confuse it.
    pub fn locate(&self, route: &Route, at: LatLon, walked: f64, ahead: f64) -> Option<OnRoute> {
        const BACK_M: f64 = 20.0;
        let p = self.pack.projection.to_local(at);
        let mut best: Option<OnRoute> = None;
        let mut done = 0.0;
        for s in &route.stretches {
            let from = done;
            done += s.length;
            if done < walked - BACK_M || from > walked + ahead {
                continue;
            }
            let (off, along) = project_onto(&[s.from, s.to], p);
            if best.is_none_or(|b| off < b.off) {
                best = Some(OnRoute {
                    off,
                    walked: from + along.min(s.length),
                });
            }
        }
        best
    }

    pub fn distance(&self, a: LatLon, b: LatLon) -> f64 {
        let local = |p| self.pack.projection.to_local(p);
        local(a).distance(local(b))
    }

    /// Leg number and place on its edge after `walked` metres.
    fn leg_at(route: &Route, walked: f64) -> Option<(usize, f64)> {
        let mut left = walked.max(0.0);
        for (n, leg) in route.legs.iter().enumerate() {
            let (lo, hi) = leg.span;
            if left <= hi - lo || n + 1 == route.legs.len() {
                let left = left.min(hi - lo);
                let at = if leg.lane.dir.reverse {
                    hi - left
                } else {
                    lo + left
                };
                return Some((n, at));
            }
            left -= hi - lo;
        }
        None
    }

    fn trip<'p>(&self, depart_unix: f64, prefs: &'p Preferences) -> Trip<'p> {
        let here = self.pack.projection.origin;
        Trip {
            prefs,
            suns: (0..SUN_TABLE_MINUTES)
                .map(|m| Sun::at(depart_unix + m as f64 * 60.0, here))
                .collect(),
        }
    }

    fn route_from(
        &self,
        start: Place,
        to: LatLon,
        depart_unix: f64,
        prefs: &Preferences,
    ) -> Result<Route, RouteError> {
        prefs.check()?;
        let goal = self.snap(to)?;
        let trip = self.trip(depart_unix, prefs);
        let lanes = self.search(start, goal, &trip)?;
        let legs: Vec<Leg> = lanes
            .iter()
            .enumerate()
            .map(|(n, &lane)| {
                let enter = (n == 0).then_some(start.at);
                let leave = (n + 1 == lanes.len()).then_some(goal.at);
                let span = self
                    .span(lane.dir, enter, leave)
                    .expect("the search only uses possible spans");
                Leg { lane, span }
            })
            .collect();
        Ok(self.describe(&legs, &trip))
    }

    pub fn distance_to_street(&self, p: LatLon) -> Result<f64, RouteError> {
        self.nearest(p).map(|n| n.0)
    }

    fn snap(&self, p: LatLon) -> Result<Place, RouteError> {
        self.nearest(p).map(|n| n.1)
    }

    fn nearest(&self, p: LatLon) -> Result<(f64, Place), RouteError> {
        let p = self.pack.projection.to_local(p);
        let mut best = (SNAP_LIMIT_M, None);
        for (i, e) in self.pack.edges.iter().enumerate() {
            let (d, at) = project_onto(&e.line, p);
            if d < best.0 {
                let edge = i as u32;
                let track = None;
                best = (d, Some(Place { edge, at, track }));
            }
        }
        let (distance, place) = best;
        let place = place.ok_or(RouteError::TooFarFromStreets)?;
        Ok((distance, place))
    }

    fn edge(&self, dir: Directed) -> &'a Edge {
        &self.pack.edges[dir.edge as usize]
    }

    fn end_node(&self, dir: Directed) -> usize {
        let e = self.edge(dir);
        (if dir.reverse { e.a } else { e.b }) as usize
    }

    fn lanes(&self, dir: Directed) -> impl Iterator<Item = Lane> + use<> {
        let n = self.edge(dir).tracks.len() as u8;
        (0..n).map(move |track| Lane { dir, track })
    }

    /// Side in walking direction.
    fn side(&self, lane: Lane) -> Side {
        let side = self.edge(lane.dir).tracks[usize::from(lane.track)].side;
        if lane.dir.reverse {
            side.flipped()
        } else {
            side
        }
    }

    fn turn_cost(&self, from: Lane, to: Lane) -> f64 {
        match (self.side(from), self.side(to)) {
            (Side::Left, Side::Right) | (Side::Right, Side::Left) => {
                let a = self.edge(from.dir).kind.side_change_cost();
                a.min(self.edge(to.dir).kind.side_change_cost())
            }
            _ => 0.0,
        }
    }

    /// Part of the edge that is walked, in metres from node `a`, if walking in
    /// this direction from `enter` (or the edge start) to `leave` (or its end)
    /// is possible.
    fn span(&self, dir: Directed, enter: Option<f64>, leave: Option<f64>) -> Option<(f64, f64)> {
        let len = self.edge(dir).length;
        let (lo, hi) = if dir.reverse {
            (leave.unwrap_or(0.0), enter.unwrap_or(len))
        } else {
            (enter.unwrap_or(0.0), leave.unwrap_or(len))
        };
        (lo <= hi).then_some((lo, hi))
    }

    /// Walks part of a lane, reporting every stretch.
    fn walk(
        &self,
        lane: Lane,
        (lo, hi): (f64, f64),
        mut now: Progress,
        trip: &Trip,
        mut visit: impl FnMut(f64, f64, usize, Light, f64),
    ) -> Progress {
        let edge = self.edge(lane.dir);
        let samples = &edge.tracks[usize::from(lane.track)].samples;
        let step = edge.length / samples.len() as f64;
        let speed = edge.kind.walking_speed();
        let base = if edge.kind == WayKind::Steps {
            trip.prefs.steps_factor
        } else {
            1.0
        };
        let first = ((lo / step) as usize).min(samples.len() - 1);
        let last = ((hi / step).ceil() as usize).clamp(first + 1, samples.len());
        for k in 0..last - first {
            let i = if lane.dir.reverse {
                last - 1 - k
            } else {
                first + k
            };
            let (s0, s1) = ((i as f64 * step).max(lo), ((i + 1) as f64 * step).min(hi));
            let len = s1 - s0;
            if len <= 0.0 {
                continue;
            }
            let sun = trip.sun(now.seconds);
            let light = samples[i].light(sun);
            let exposure = light.exposure(trip.prefs.tree_transmission);
            if light == Light::Sun {
                now.sun_streak += len;
            } else {
                now.sun_streak = 0.0;
            }
            let mut sun_cost = exposure * (trip.prefs.sun_factor - 1.0);
            if now.sun_streak > trip.prefs.long_sun_m {
                sun_cost *= 1.0 + trip.prefs.long_sun_extra;
            }
            now.cost += len * (base + sun_cost);
            now.seconds += len / speed;
            visit(s0, s1, i, light, now.sun_streak);
        }
        now
    }

    fn search(&self, start: Place, goal: Place, trip: &Trip) -> Result<Vec<Lane>, RouteError> {
        let mut labels: Vec<Option<Label>> = vec![None; self.pack.edges.len() * 4];
        let mut settled = vec![false; labels.len()];
        let mut queue = BinaryHeap::new();
        // Cheapest complete route so far: cost, last full lane, final lane.
        let mut best: Option<(f64, Option<usize>, Lane)> = None;
        let mut finish = |cost: f64, before: Option<usize>, last: Lane| {
            if best.is_none_or(|b| cost < b.0) {
                best = Some((cost, before, last));
            }
            best.map_or(f64::INFINITY, |b| b.0)
        };

        let mut limit = f64::INFINITY;
        for reverse in [false, true] {
            let dir = Directed {
                edge: start.edge,
                reverse,
            };
            for lane in self.lanes(dir) {
                // Stepping over to the other pavement right away is not free.
                let begin = Progress {
                    cost: match start.track {
                        Some(t) if t != lane.track => self.edge(dir).kind.side_change_cost(),
                        _ => 0.0,
                    },
                    ..Progress::default()
                };
                if start.edge == goal.edge
                    && let Some(span) = self.span(dir, Some(start.at), Some(goal.at))
                {
                    let end = self.walk(lane, span, begin, trip, |_, _, _, _, _| {});
                    limit = finish(end.cost, None, lane);
                }
                if let Some(span) = self.span(dir, Some(start.at), None) {
                    let done = self.walk(lane, span, begin, trip, |_, _, _, _, _| {});
                    labels[lane.index()] = Some(Label {
                        done,
                        came_from: None,
                    });
                    queue.push(Queued {
                        cost: done.cost,
                        lane: lane.index(),
                    });
                }
            }
        }

        while let Some(Queued { cost, lane: index }) = queue.pop() {
            if cost >= limit {
                break;
            }
            if std::mem::replace(&mut settled[index], true) {
                continue;
            }
            let here = Lane::from_index(index);
            let done = labels[index].expect("queued lanes have labels").done;
            for &dir in &self.leaving[self.end_node(here.dir)] {
                // Turning back is never useful: the search already starts in
                // both directions.
                if dir.edge == here.dir.edge {
                    continue;
                }
                for next in self.lanes(dir) {
                    let mut at_corner = done;
                    at_corner.cost += self.turn_cost(here, next);
                    if dir.edge == goal.edge
                        && let Some(span) = self.span(dir, None, Some(goal.at))
                    {
                        let end = self.walk(next, span, at_corner, trip, |_, _, _, _, _| {});
                        limit = finish(end.cost, Some(index), next);
                    }
                    let i = next.index();
                    if settled[i] {
                        continue;
                    }
                    let span = (0.0, self.edge(dir).length);
                    let arrived = self.walk(next, span, at_corner, trip, |_, _, _, _, _| {});
                    if labels[i].is_none_or(|l| arrived.cost < l.done.cost) {
                        labels[i] = Some(Label {
                            done: arrived,
                            came_from: Some(index),
                        });
                        queue.push(Queued {
                            cost: arrived.cost,
                            lane: i,
                        });
                    }
                }
            }
        }

        let (_, mut before, last) = best.ok_or(RouteError::NoPath)?;
        let mut lanes = vec![last];
        while let Some(i) = before {
            lanes.push(Lane::from_index(i));
            before = labels[i]
                .expect("a path only visits labelled lanes")
                .came_from;
        }
        lanes.reverse();
        Ok(lanes)
    }

    fn describe(&self, legs: &[Leg], trip: &Trip) -> Route {
        let mut route = Route {
            legs: legs.to_vec(),
            ..Route::default()
        };
        let mut now = Progress::default();
        for (n, &Leg { lane, span }) in legs.iter().enumerate() {
            if n > 0 {
                now.cost += self.turn_cost(legs[n - 1].lane, lane);
            }
            let edge = self.edge(lane.dir);
            let samples = &edge.tracks[usize::from(lane.track)].samples;
            let azimuth = trip.sun(now.seconds).azimuth;
            now = self.walk(lane, span, now, trip, |s0, s1, i, light, streak| {
                let len = s1 - s0;
                // Shift the centre line onto the pavement the sample sits on.
                let middle = (i as f64 + 0.5) * edge.length / samples.len() as f64;
                let (centre, _) = point_along(&edge.line, middle);
                let (dx, dy) = (samples[i].at.x - centre.x, samples[i].at.y - centre.y);
                let shifted = |at: f64| {
                    let (p, _) = point_along(&edge.line, at);
                    Point {
                        x: p.x + dx,
                        y: p.y + dy,
                    }
                };
                let (from, to) = if lane.dir.reverse { (s1, s0) } else { (s0, s1) };
                let guessed = samples[i].is_guessed_towards(azimuth);
                route.length += len;
                match light {
                    Light::Sun => route.sun_m += len,
                    Light::Tree => route.tree_m += len,
                    Light::Building => route.building_m += len,
                    Light::Night => {}
                }
                if guessed && light != Light::Night {
                    route.guessed_m += len;
                }
                route.longest_sun_m = route.longest_sun_m.max(streak);
                route.stretches.push(Stretch {
                    from: shifted(from),
                    to: shifted(to),
                    length: len,
                    light,
                    guessed,
                });
            });
            let (side, length) = (self.side(lane), span.1 - span.0);
            match route.steps.last_mut() {
                Some(s) if s.name == edge.name && s.kind == edge.kind && s.side == side => {
                    s.length += length;
                }
                _ => route.steps.push(Step {
                    name: edge.name.clone(),
                    kind: edge.kind,
                    side,
                    length,
                }),
            }
        }
        route.cost = now.cost;
        route.seconds = now.seconds;
        route
    }
}
