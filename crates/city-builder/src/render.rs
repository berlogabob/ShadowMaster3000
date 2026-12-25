//! A plain SVG picture of streets, light and routes, for checking by eye.

use crate::input::{Building, Tree};
use shade_core::geo::{LatLon, Point};
use shade_core::pack::CityPack;
use shade_core::route::Route;
use shade_core::shade::Light;
use shade_core::sun::Sun;
use std::fmt::Write;

fn colour(light: Light) -> &'static str {
    match light {
        Light::Sun => "#f0a202",
        Light::Tree => "#4c9f50",
        Light::Building | Light::Night => "#3d5a80",
    }
}

fn escape(text: &str) -> String {
    text.replace('&', "&amp;").replace('<', "&lt;")
}

pub struct Picture<'a> {
    pub pack: &'a CityPack,
    pub buildings: &'a [Building],
    pub trees: &'a [Tree],
    pub sun: Sun,
    /// The first is drawn thin (shortest), the second thick (shady).
    pub routes: Vec<&'a Route>,
    pub ends: Option<(LatLon, LatLon)>,
}

impl Picture<'_> {
    pub fn svg(&self) -> String {
        let (mut lo, mut hi) = ((f32::MAX, f32::MAX), (f32::MIN, f32::MIN));
        let mut cover = |p: Point| {
            lo = (lo.0.min(p.x), lo.1.min(p.y));
            hi = (hi.0.max(p.x), hi.1.max(p.y));
        };
        if self.routes.is_empty() {
            self.pack
                .edges
                .iter()
                .flat_map(|e| &e.line)
                .for_each(|p| cover(*p));
        } else {
            let stretches = self.routes.iter().flat_map(|r| &r.stretches);
            stretches.for_each(|s| cover(s.from));
        }
        let pad = 60.0;
        let (w, h) = (hi.0 - lo.0 + 2.0 * pad, hi.1 - lo.1 + 2.0 * pad);
        let at = |p: Point| (p.x - lo.0 + pad, hi.1 - p.y + pad);

        let mut s = format!(
            "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {w:.0} {h:.0}' \
             stroke-linecap='round'><rect width='100%' height='100%' fill='#f4f1ea'/>"
        );
        s += "<g fill='#d5cfc4' stroke='#bdb5a6' stroke-width='.4' fill-rule='evenodd'>";
        for b in self.buildings {
            s += "<path d='";
            for ring in &b.shape {
                for (i, p) in ring.iter().enumerate() {
                    let (x, y) = at(*p);
                    let _ = write!(s, "{}{x:.1} {y:.1}", if i == 0 { 'M' } else { 'L' });
                }
                s.push('Z');
            }
            s += "'/>";
        }
        s += "</g><g fill='#b9d8b0'>";
        for t in self.trees {
            let (x, y) = at(t.at);
            let _ = write!(
                s,
                "<circle cx='{x:.1}' cy='{y:.1}' r='{:.1}'/>",
                t.crown_radius
            );
        }
        s += "</g>";

        let mut line = |a: Point, b: Point, colour: &str, width: f32, opacity: f32| {
            let ((x1, y1), (x2, y2)) = (at(a), at(b));
            let _ = write!(
                s,
                "<path d='M{x1:.1} {y1:.1}L{x2:.1} {y2:.1}' stroke='{colour}' \
                 stroke-width='{width}' opacity='{opacity}'/>"
            );
        };
        let faint = if self.routes.is_empty() { 1.0 } else { 0.35 };
        for t in self.pack.edges.iter().flat_map(|e| &e.tracks) {
            for pair in t.samples.windows(2) {
                line(
                    pair[0].at,
                    pair[1].at,
                    colour(pair[0].light(self.sun)),
                    1.6,
                    faint,
                );
            }
        }
        for (i, r) in self.routes.iter().enumerate() {
            let width = if i == 0 { 4.0 } else { 7.0 };
            for t in &r.stretches {
                line(t.from, t.to, "#ffffff", width + 3.0, 1.0);
            }
            for t in &r.stretches {
                line(t.from, t.to, colour(t.light), width, 1.0);
            }
        }
        if let Some((a, b)) = self.ends {
            for (p, name) in [(a, "A"), (b, "B")] {
                let (x, y) = at(self.pack.projection.to_local(p));
                let _ = write!(
                    s,
                    "<circle cx='{x:.1}' cy='{y:.1}' r='14' fill='#1d1d1f'/>\
                     <text x='{x:.1}' y='{:.1}' font-family='sans-serif' font-size='18' \
                     font-weight='700' fill='#fff' text-anchor='middle'>{name}</text>",
                    y + 6.5
                );
            }
        }
        // The data licences ask for this on every map.
        let _ = write!(
            s,
            "<text x='8' y='{:.0}' font-family='sans-serif' font-size='{:.1}' \
             fill='#555'>{}</text>",
            h - 8.0,
            w / 95.0,
            escape(&self.pack.attribution)
        );
        s + "</svg>"
    }
}
