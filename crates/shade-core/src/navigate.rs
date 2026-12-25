//! Leads a walker to the destination and keeps the route right while the sun
//! moves, the walker strays, or simply stops for a coffee.
//!
//! The navigator has no clock and no timer. The app tells it where the walker
//! is and what time it is, as often as it likes.

use crate::geo::LatLon;
use crate::route::{Preferences, Route, RouteError, Router};

/// Further from the route than this, the walker has left it.
const STRAYED_M: f64 = 35.0;
const SQUARE_M: f64 = 15.0;
const ARRIVED_M: f64 = 20.0;
/// How often a better way is looked for while the walker follows the route.
const LOOK_AGAIN_S: f64 = 60.0;
/// A new way must be cheaper by this share and by this many shaded metres.
/// Smaller gains are not worth disturbing anyone.
const WORTH_SHARE: f64 = 0.05;
const WORTH_M: f64 = 20.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    /// Keep going.
    Same,
    /// The sun moved, so another way is better now.
    BetterShade,
    /// The walker left the route and got a new one.
    Strayed,
    Arrived,
}

pub struct Navigator {
    to: LatLon,
    prefs: Preferences,
    /// Follow the sun. Without it only leaving the route gives a new one.
    pub live: bool,
    route: Route,
    walked: f64,
    looked_at: f64,
    here: LatLon,
    arrived: bool,
}

impl Navigator {
    pub fn start(
        router: &Router,
        from: LatLon,
        to: LatLon,
        now: f64,
        prefs: Preferences,
        live: bool,
    ) -> Result<Self, RouteError> {
        Ok(Self {
            to,
            prefs,
            live,
            route: router.route(from, to, now, &prefs)?,
            walked: 0.0,
            looked_at: now,
            here: from,
            arrived: false,
        })
    }

    /// The way still ahead, with the light expected when walking on now.
    pub fn ahead(&self, router: &Router, now: f64) -> Result<Route, RouteError> {
        router.remaining(&self.route, self.walked, now, &self.prefs)
    }

    /// New slider position while walking: the rest of the way changes at once.
    pub fn set_preferences(
        &mut self,
        router: &Router,
        prefs: Preferences,
        now: f64,
    ) -> Result<(), RouteError> {
        let route = router.route_onwards(&self.route, self.walked, self.to, now, &prefs)?;
        self.prefs = prefs;
        self.follow(route, now);
        Ok(())
    }

    /// Call with every new position, and also now and then while the walker
    /// stands still: the sun does not wait.
    pub fn update(&mut self, router: &Router, at: LatLon, now: f64) -> Result<Event, RouteError> {
        if self.arrived {
            return Ok(Event::Arrived);
        }
        let moved = router.distance(self.here, at);
        self.here = at;
        // Look only as far ahead as the walker can have come.
        let place = router.locate(&self.route, at, self.walked, moved + STRAYED_M);
        let on_route = match place {
            Some(p) if p.off <= STRAYED_M => Some(p),
            // In a wide square every street is far away. That is no mistake.
            Some(p) if p.off <= router.distance_to_street(at)? + SQUARE_M => Some(p),
            _ => None,
        };
        let Some(place) = on_route else {
            let route = router.route(at, self.to, now, &self.prefs)?;
            self.follow(route, now);
            return Ok(Event::Strayed);
        };
        self.walked = place.walked;
        if self.route.length - self.walked <= ARRIVED_M {
            self.arrived = true;
            return Ok(Event::Arrived);
        }
        // `abs`: the phone's clock may be set back.
        if !self.live || (now - self.looked_at).abs() < LOOK_AGAIN_S {
            return Ok(Event::Same);
        }
        self.looked_at = now;
        let current = self.ahead(router, now)?;
        let other = router.route_onwards(&self.route, self.walked, self.to, now, &self.prefs)?;
        let gain = current.cost - other.cost;
        if gain > WORTH_M && gain > current.cost * WORTH_SHARE {
            self.follow(other, now);
            return Ok(Event::BetterShade);
        }
        Ok(Event::Same)
    }

    fn follow(&mut self, route: Route, now: f64) {
        self.route = route;
        self.walked = 0.0;
        self.looked_at = now;
    }
}
