//! Reads the neutral input files (see tools/fetch_city.py).

use anyhow::{Context, Result, bail};
use serde::Deserialize;
use serde::de::DeserializeOwned;
use shade_core::geo::{LatLon, Point, Projection};
use shade_core::pack::WayKind;
use std::path::Path;

#[derive(Debug, Deserialize)]
pub struct City {
    pub name: String,
    /// West, south, east, north.
    pub bbox: [f64; 4],
    pub attribution: String,
}

impl City {
    pub fn projection(&self) -> Projection {
        let [w, s, e, n] = self.bbox;
        Projection::new(LatLon {
            lat: (s + n) / 2.0,
            lon: (w + e) / 2.0,
        })
    }
}

/// Outer ring first, then holes. Rings are closed.
pub type Polygon = Vec<Vec<Point>>;

#[derive(Debug)]
pub struct Building {
    pub id: String,
    pub shape: Polygon,
    pub height: Option<f64>,
    pub floors: Option<f64>,
}

#[derive(Debug)]
pub struct Tree {
    pub at: Point,
    pub height: f64,
    pub crown_radius: f64,
}

#[derive(Debug)]
pub struct Way {
    pub from: String,
    pub to: String,
    pub kind: WayKind,
    pub name: Option<String>,
    /// Tunnel or roofed passage.
    pub covered: bool,
    pub line: Vec<Point>,
}

#[derive(Debug)]
pub struct Input {
    pub city: City,
    pub projection: Projection,
    pub buildings: Vec<Building>,
    pub trees: Vec<Tree>,
    pub ways: Vec<Way>,
}

/// Used for mapped trees without a size. Small street trees are the ones that
/// usually lack it.
const DEFAULT_TREE_HEIGHT_M: f64 = 6.0;
const DEFAULT_CROWN_RADIUS_M: f64 = 2.5;

#[derive(Deserialize)]
struct Collection<P> {
    features: Vec<Feature<P>>,
}

#[derive(Deserialize)]
struct Feature<P> {
    geometry: Geometry,
    properties: P,
}

type Position = [f64; 2];

#[derive(Deserialize)]
#[serde(tag = "type", content = "coordinates")]
enum Geometry {
    Point(Position),
    LineString(Vec<Position>),
    Polygon(Vec<Vec<Position>>),
    MultiPolygon(Vec<Vec<Vec<Position>>>),
}

#[derive(Deserialize)]
struct BuildingProps {
    id: String,
    height: Option<f64>,
    floors: Option<f64>,
}

#[derive(Deserialize)]
struct TreeProps {
    height: Option<f64>,
    crown_radius: Option<f64>,
}

#[derive(Deserialize)]
struct WayProps {
    from: String,
    to: String,
    kind: String,
    name: Option<String>,
    #[serde(default)]
    covered: bool,
}

fn read<T: DeserializeOwned>(path: &Path) -> Result<T> {
    let text = std::fs::read(path).with_context(|| format!("cannot read {}", path.display()))?;
    serde_json::from_slice(&text).with_context(|| format!("cannot parse {}", path.display()))
}

fn way_kind(name: &str) -> Result<WayKind> {
    Ok(match name {
        "footway" => WayKind::Footway,
        "crosswalk" => WayKind::Crosswalk,
        "steps" => WayKind::Steps,
        "pedestrian" => WayKind::Pedestrian,
        "minor_road" => WayKind::MinorRoad,
        "medium_road" => WayKind::MediumRoad,
        "major_road" => WayKind::MajorRoad,
        other => bail!("unknown street kind {other:?}"),
    })
}

impl Input {
    pub fn read(dir: &Path) -> Result<Input> {
        let city: City = read(&dir.join("city.json"))?;
        let projection = city.projection();
        let local = |line: &[Position]| -> Vec<Point> {
            line.iter()
                .map(|&[lon, lat]| projection.to_local(LatLon { lat, lon }))
                .collect()
        };

        let mut buildings = Vec::new();
        let file: Collection<BuildingProps> = read(&dir.join("buildings.geojson"))?;
        for f in file.features {
            let shapes = match f.geometry {
                Geometry::Polygon(p) => vec![p],
                Geometry::MultiPolygon(m) => m,
                _ => bail!("building {} is not a polygon", f.properties.id),
            };
            buildings.extend(shapes.iter().map(|rings| Building {
                id: f.properties.id.clone(),
                shape: rings.iter().map(|r| local(r)).collect(),
                height: f.properties.height,
                floors: f.properties.floors,
            }));
        }

        let mut trees = Vec::new();
        let file: Collection<TreeProps> = read(&dir.join("trees.geojson"))?;
        for f in file.features {
            let Geometry::Point(at) = f.geometry else {
                bail!("a tree is not a point");
            };
            trees.push(Tree {
                at: local(&[at])[0],
                height: f.properties.height.unwrap_or(DEFAULT_TREE_HEIGHT_M),
                crown_radius: f.properties.crown_radius.unwrap_or(DEFAULT_CROWN_RADIUS_M),
            });
        }

        let mut ways = Vec::new();
        let file: Collection<WayProps> = read(&dir.join("walkways.geojson"))?;
        for f in file.features {
            let Geometry::LineString(line) = f.geometry else {
                bail!("a street is not a line");
            };
            ways.push(Way {
                from: f.properties.from,
                to: f.properties.to,
                kind: way_kind(&f.properties.kind)?,
                name: f.properties.name,
                covered: f.properties.covered,
                line: local(&line),
            });
        }
        Ok(Input {
            city,
            projection,
            buildings,
            trees,
            ways,
        })
    }
}
