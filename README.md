# ShadowMaster3000

Open-source walking navigation that keeps you in the shade.

**Status: early prototype.** The app shows which side of a street is in shade at
a given minute and leads you from A to B with less sun. The pilot area is Baixa
and Alfama in Lisbon.

- A slider goes from the shortest way to maximum shade, where you walk as much
  in the shade as possible even if it takes longer.
- With "Real-time shade" on, the rest of the way is recalculated from where you
  are as the sun moves, also after you stopped somewhere. Leaving the way always
  gives you a new one.
- A trial walk shows all this at 20 times the speed, from your sofa.
- Find a street, a square or a sight by name, or tap the map. House numbers and
  most cafés are not in the search yet.
- Save places to favourites. Import them from KMZ, KML, GPX and GeoJSON files of
  CoMaps, Organic Maps and other map apps, and export them as KMZ, GPX or
  GeoJSON. Tracks in a file are left out.
- The map, the search and the routes work without internet. There is no account.
  Your location and your places stay on the phone.

The shade is calculated, not yet checked on the street. Do not rely on it to
protect you from heat.

## Parts

| Part | What it does |
| --- | --- |
| `crates/shade-core` | Sun position, shade lookup, routing. No file or network access, made to run on a phone |
| `crates/city-builder` | Turns map data into one city pack file, draws and measures results |
| `crates/shade-ffi` | Connects the engine to the app |
| `app` | The Flutter app for Android and iOS. Linux is there for development |
| `app/design` | [Design tokens and FigCraft screens](app/design/README.md), Material Design 3 |
| `tools/fetch_city.py` | Downloads open data for an area |

## Run the app

You need Flutter 3.50 or newer and [rustup](https://rustup.rs). The Rust part is
built automatically.

```sh
cd app
flutter run
```

Every pull request also builds an Android APK, see the artifacts of its checks.
Keep the screen on while walking: the app does not run in the background yet.

## Build a city

You need Rust and Python 3. To use the result in the app, copy it to
`app/assets/lisbon.smpk`, and `places.json`, the names for the search, to
`app/assets/lisbon_places.json`.

```sh
python3 -m venv .venv && . .venv/bin/activate
pip install -r tools/requirements.txt
python tools/fetch_city.py --name "Lisboa: Baixa e Alfama" \
    --bbox=-9.145,38.705,-9.122,38.719 --out data/lisbon

cargo run --release -p city-builder -- build data/lisbon data/lisbon.smpk

# From Rossio to the Alfama viewpoints on a July afternoon
cargo run --release -p city-builder -- route data/lisbon.smpk \
    --from 38.7139,-9.1394 --to 38.7118,-9.1300 --at 2027-07-15T16:00:00+01:00 \
    --svg data/route.svg --input data/lisbon
```

In the picture the thin line is the shortest route and the thick one the shady
route. Blue is building shade, green is tree shade, orange is sun.
`map` draws the light on every street, `evaluate` compares routes on random
trips.

## How it works

For every 5 m of pavement, on both sides of a street, the pack stores how high
the sky is blocked in 36 directions. If the sun is lower than that, the spot is
in shade, so one pack works for any day and minute. Buildings and trees are
stored apart, because crowns let some light through.

A route costs its length, plus extra for sunny metres, more after 150 m of sun
without a break, plus extra for changing sides of a street. `--balance` is
the slider of the app: 0 is the shortest walk, 0.5 counts a sunny metre as three
shaded ones, 1 as fifty, which
is as little sun as the streets allow. Motorways, trunk roads and
metro corridors are left out before any shade is calculated.

## Building heights

In the pilot area about a third of the buildings have a height or a number of
floors in OpenStreetMap. The others get the median of their five nearest
neighbours, and every result says how many metres of a route rest on such
guesses.

To use better heights, put a `heights.csv` with `building id,height in metres`
lines next to the other input files. It wins over everything else.

## Known limits

- The ground is treated as flat, so hills cast no shade yet.
- Sunlight that slips in under tree crowns is ignored, and crowns are treated as
  if they always had leaves.
- Streets come without data about missing pavements. Crossing at a corner costs
  nothing extra, only changing sides along a street does.
- Pavement positions are estimated from the type of street.

## Tests

```sh
cargo test
(cd app && flutter test)
python3 -m unittest discover -s tools
```

## Licences

Code: [AGPL-3.0](LICENSE). City packs, including
`app/assets/lisbon.smpk` and `lisbon_places.json`, are under the ODbL. They contain data © OpenStreetMap contributors, via Overture Maps Foundation
([ODbL](https://opendatacommons.org/licenses/odbl/)), and canopy heights from
Meta and World Resources Institute (CC BY 4.0). Keep the attribution stored in
the pack visible wherever you show it.
