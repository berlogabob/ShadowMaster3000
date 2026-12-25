use anyhow::{Context, Result, ensure};
use city_builder::input::Input;
use city_builder::render::Picture;
use city_builder::{build, check, heights};
use clap::{Args, Parser, Subcommand};
use shade_core::geo::LatLon;
use shade_core::pack::{CityPack, Side};
use shade_core::route::{Preferences, Route, Router};
use shade_core::sun::Sun;
use std::path::{Path, PathBuf};
use std::time::Instant;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

/// Builds city packs and tries out shady routes.
#[derive(Parser)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Make a city pack from the files of tools/fetch_city.py.
    Build { input: PathBuf, pack: PathBuf },
    /// Compare the shortest and the shady route between two points.
    Route {
        pack: PathBuf,
        #[arg(long, value_parser = place, allow_hyphen_values = true, value_name = "LAT,LON")]
        from: LatLon,
        #[arg(long, value_parser = place, allow_hyphen_values = true, value_name = "LAT,LON")]
        to: LatLon,
        /// Departure, for example 2027-07-15T16:00:00+01:00
        #[arg(long, value_parser = moment)]
        at: f64,
        #[command(flatten)]
        taste: Taste,
        #[command(flatten)]
        drawing: Drawing,
    },
    /// Draw the light on every street at one moment.
    Map {
        pack: PathBuf,
        #[arg(long, value_parser = moment)]
        at: f64,
        #[command(flatten)]
        drawing: Drawing,
    },
    /// Measure how much sun the router saves on random trips.
    Evaluate {
        pack: PathBuf,
        /// Departure times, can be given several times.
        #[arg(long, value_parser = moment, required = true)]
        at: Vec<f64>,
        #[arg(long, default_value_t = 50)]
        pairs: usize,
        #[command(flatten)]
        taste: Taste,
    },
}

#[derive(Args)]
struct Taste {
    /// The app's slider: 0 = shortest, 0.5 = normal, 1 = as little sun as
    /// possible at any length.
    #[arg(long, default_value_t = 0.5)]
    balance: f64,
}

#[derive(Args)]
struct Drawing {
    /// Write a picture here. Needs --input for houses and trees.
    #[arg(long)]
    svg: Option<PathBuf>,
    /// Folder the pack was built from.
    #[arg(long, requires = "svg")]
    input: Option<PathBuf>,
}

fn place(text: &str) -> Result<LatLon> {
    let (lat, lon) = text.split_once(',').context("expected LAT,LON")?;
    let (lat, lon) = (lat.trim().parse()?, lon.trim().parse()?);
    ensure!(
        (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon),
        "not a place on Earth"
    );
    Ok(LatLon { lat, lon })
}

fn moment(text: &str) -> Result<f64> {
    let t = OffsetDateTime::parse(text, &Rfc3339)
        .context("expected a time like 2027-07-15T16:00:00+01:00")?;
    Ok(t.unix_timestamp() as f64)
}

fn load(path: &Path) -> Result<CityPack> {
    let bytes = std::fs::read(path).with_context(|| format!("cannot read {}", path.display()))?;
    Ok(CityPack::from_bytes(&bytes)?)
}

impl Drawing {
    fn save(
        &self,
        pack: &CityPack,
        sun: Sun,
        routes: Vec<&Route>,
        ends: Option<(LatLon, LatLon)>,
    ) -> Result<()> {
        let Some(path) = &self.svg else {
            return Ok(());
        };
        let input = self.input.as_deref().map(Input::read).transpose()?;
        let (buildings, trees) = match &input {
            Some(i) => (i.buildings.as_slice(), i.trees.as_slice()),
            None => (&[][..], &[][..]),
        };
        let picture = Picture {
            pack,
            buildings,
            trees,
            sun,
            routes,
            ends,
        };
        std::fs::write(path, picture.svg())?;
        println!("picture: {}", path.display());
        Ok(())
    }
}

fn percent(share: f64) -> String {
    format!("{:.0} %", share * 100.0)
}

fn print_route(name: &str, r: &Route) {
    println!(
        "{name}: {:.0} m, {:.0} min | sun {:.0} m, trees {:.0} m, buildings {:.0} m | \
         longest in the sun {:.0} m | on guessed heights {:.0} m",
        r.length,
        r.seconds / 60.0,
        r.sun_m,
        r.tree_m,
        r.building_m,
        r.longest_sun_m,
        r.guessed_m
    );
}

fn main() -> Result<()> {
    match Cli::parse().command {
        Command::Build { input, pack } => build_pack(&input, &pack),
        Command::Route {
            pack,
            from,
            to,
            at,
            taste,
            drawing,
        } => {
            let pack = load(&pack)?;
            let router = Router::new(&pack);
            let sun = Sun::at(at, from);
            println!(
                "sun: {:.0}° high, azimuth {:.0}°",
                sun.elevation, sun.azimuth
            );
            let short = router.route(from, to, at, &Preferences::shortest())?;
            let shady = router.route(from, to, at, &Preferences::balance(taste.balance))?;
            print_route("shortest", &short);
            print_route("shady   ", &shady);
            for s in &shady.steps {
                let side = match s.side {
                    Side::Left => ", left side",
                    Side::Right => ", right side",
                    Side::Center => "",
                };
                let name = s.name.as_deref().unwrap_or("(no name)");
                println!("  {:>4.0} m  {name} [{:?}{side}]", s.length, s.kind);
            }
            drawing.save(&pack, sun, vec![&short, &shady], Some((from, to)))
        }
        Command::Map { pack, at, drawing } => {
            let pack = load(&pack)?;
            let sun = Sun::at(at, pack.projection.origin);
            let [building, tree, open] = check::light_shares(&pack, sun);
            println!(
                "sun: {:.0}° high, azimuth {:.0}°",
                sun.elevation, sun.azimuth
            );
            println!(
                "building shade {}, tree shade {}, sun {}",
                percent(building),
                percent(tree),
                percent(open)
            );
            drawing.save(&pack, sun, vec![], None)
        }
        Command::Evaluate {
            pack,
            at,
            pairs,
            taste,
        } => {
            let pack = load(&pack)?;
            let router = Router::new(&pack);
            let pairs = check::random_pairs(&pack, pairs);
            let prefs = Preferences::balance(taste.balance);
            for t in at {
                let begin = Instant::now();
                let c = check::compare(&router, &pairs, t, &prefs);
                let sun = Sun::at(t, pack.projection.origin);
                println!(
                    "sun {:>2.0}° high | {} trips | median: {} less sun, {} longer | \
                     at least a quarter less sun on {} of trips | {} on guessed heights | \
                     {:.1} ms per route",
                    sun.elevation,
                    c.pairs,
                    percent(c.less_sun),
                    percent(c.longer),
                    percent(c.clear_wins),
                    percent(c.guessed),
                    begin.elapsed().as_secs_f64() * 500.0 / c.pairs.max(1) as f64
                );
            }
            Ok(())
        }
    }
}

fn build_pack(input: &Path, out: &Path) -> Result<()> {
    let begin = Instant::now();
    let supplied = heights::read_supplied(&input.join("heights.csv"))?;
    let built = build::build(Input::read(input)?, &supplied);
    ensure!(
        !built.pack.edges.is_empty(),
        "there are no streets in the input"
    );
    let bytes = built.pack.to_bytes();
    std::fs::write(out, &bytes).with_context(|| format!("cannot write {}", out.display()))?;

    let edges = &built.pack.edges;
    let streets: f64 = edges.iter().map(|e| e.length).sum();
    let pavements: f64 = edges.iter().map(|e| e.length * e.tracks.len() as f64).sum();
    println!(
        "{}: {:.1} km of streets, {:.1} km of pavements, {} edges ({} cut off and dropped)",
        built.pack.name,
        streets / 1000.0,
        pavements / 1000.0,
        edges.len(),
        built.dropped_edges
    );
    println!("building heights: {:?}", built.height_sources);
    println!(
        "pack: {:.2} MB, {:.1} KB per km of pavement, built in {:.1} s",
        bytes.len() as f64 / 1e6,
        bytes.len() as f64 / pavements,
        begin.elapsed().as_secs_f64()
    );
    // Summer solstice, every hour of the day.
    let suns: Vec<Sun> = (0..24)
        .map(|h| {
            Sun::at(
                1_813_536_000.0 + f64::from(h) * 3600.0,
                built.pack.projection.origin,
            )
        })
        .filter(Sun::is_up)
        .collect();
    println!(
        "stored profile agrees with the exact shadow on {:.1} % of checks",
        check::storage_accuracy(&built, &suns) * 100.0
    );
    Ok(())
}
