//! The city pack: everything the phone needs for one area, in one file.

use crate::geo::{Point, Projection, line_length};
use crate::shade::{Horizon, Light, light_at};
use crate::sun::Sun;
use serde::{Deserialize, Serialize};

const MAGIC: &[u8; 4] = b"SMPK";
pub const FORMAT_VERSION: u16 = 2;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum WayKind {
    Footway,
    Crosswalk,
    Steps,
    Pedestrian,
    /// Residential, living and service streets.
    MinorRoad,
    /// Tertiary and unclassified streets.
    MediumRoad,
    /// Primary and secondary streets.
    MajorRoad,
}

impl WayKind {
    pub fn walking_speed(self) -> f64 {
        match self {
            WayKind::Steps => 0.7,
            _ => 1.3,
        }
    }

    /// Extra metres charged for changing pavement along such a street.
    pub fn side_change_cost(self) -> f64 {
        match self {
            WayKind::MajorRoad => 80.0,
            WayKind::MediumRoad => 30.0,
            WayKind::MinorRoad => 10.0,
            // No traffic, but nobody wants to weave from side to side.
            WayKind::Pedestrian => 10.0,
            _ => 0.0,
        }
    }
}

/// Side of the street, seen when walking from node `a` to node `b`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Side {
    Left,
    Right,
    Center,
}

impl Side {
    pub fn flipped(self) -> Side {
        match self {
            Side::Left => Side::Right,
            Side::Right => Side::Left,
            Side::Center => Side::Center,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Sample {
    pub at: Point,
    pub buildings: Horizon,
    pub trees: Horizon,
    /// Bit `i` is set when the building that blocks direction `i` has a
    /// guessed height.
    pub guessed: u64,
}

impl Sample {
    pub fn light(&self, sun: Sun) -> Light {
        light_at(&self.buildings, &self.trees, sun)
    }

    /// Whether the skyline towards the sun rests on a guessed height.
    pub fn is_guessed_towards(&self, azimuth: f64) -> bool {
        let n = crate::shade::DIRECTIONS as f64;
        let i = (azimuth / 360.0 * n).round().rem_euclid(n) as u32;
        self.guessed >> i & 1 == 1
    }
}

/// One walkable line of an edge. Its samples sit in the middle of equal
/// stretches, in order from node `a` to node `b`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Track {
    pub side: Side,
    pub samples: Vec<Sample>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Edge {
    pub a: u32,
    pub b: u32,
    pub kind: WayKind,
    pub name: Option<String>,
    pub line: Vec<Point>,
    pub length: f64,
    pub tracks: Vec<Track>,
}

/// Shapes for drawing the map. The router does not use them.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Backdrop {
    /// Outer ring first, then courtyards.
    pub buildings: Vec<Vec<Vec<Point>>>,
    /// Centre and crown radius.
    pub trees: Vec<(Point, f32)>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CityPack {
    pub name: String,
    /// Must be shown to the user, the data licences require it.
    pub attribution: String,
    pub projection: Projection,
    pub node_count: u32,
    pub edges: Vec<Edge>,
    pub backdrop: Backdrop,
}

#[derive(Debug, PartialEq, Eq)]
pub enum PackError {
    NotAPack,
    UnsupportedVersion(u16),
    Corrupt(&'static str),
}

impl std::fmt::Display for PackError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            PackError::NotAPack => write!(f, "this file is not a city pack"),
            PackError::UnsupportedVersion(v) => write!(
                f,
                "city pack format {v} is not supported, expected {FORMAT_VERSION}"
            ),
            PackError::Corrupt(what) => write!(f, "the city pack is damaged: {what}"),
        }
    }
}

impl std::error::Error for PackError {}

impl CityPack {
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = MAGIC.to_vec();
        out.extend(FORMAT_VERSION.to_le_bytes());
        postcard::to_extend(self, out).expect("writing to memory cannot fail")
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, PackError> {
        let body = bytes.strip_prefix(MAGIC).ok_or(PackError::NotAPack)?;
        let (version, body) = body
            .split_first_chunk::<2>()
            .ok_or(PackError::Corrupt("header"))?;
        let version = u16::from_le_bytes(*version);
        if version != FORMAT_VERSION {
            return Err(PackError::UnsupportedVersion(version));
        }
        let pack: CityPack =
            postcard::from_bytes(body).map_err(|_| PackError::Corrupt("contents"))?;
        pack.validate()?;
        Ok(pack)
    }

    /// Checks what the router relies on, so a bad file cannot make it panic.
    fn validate(&self) -> Result<(), PackError> {
        for e in &self.edges {
            if e.a >= self.node_count || e.b >= self.node_count {
                return Err(PackError::Corrupt("edge without a node"));
            }
            let finite = e.line.iter().all(|p| p.x.is_finite() && p.y.is_finite());
            if e.line.len() < 2 || !finite || !e.length.is_finite() || e.length <= 0.0 {
                return Err(PackError::Corrupt("edge geometry"));
            }
            if (line_length(&e.line) - e.length).abs() > 1.0 {
                return Err(PackError::Corrupt("edge length"));
            }
            if e.tracks.is_empty() || e.tracks.len() > 2 {
                return Err(PackError::Corrupt("edge tracks"));
            }
            for t in &e.tracks {
                let ok = |s: &Sample| s.buildings.is_valid() && s.trees.is_valid();
                if t.samples.is_empty() || !t.samples.iter().all(ok) {
                    return Err(PackError::Corrupt("shade samples"));
                }
            }
        }
        Ok(())
    }
}
