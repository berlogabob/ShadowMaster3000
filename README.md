# ShadowMaster3000

Open-source walking navigation that keeps you in the shade.

**Status: early prototype.** There is no app yet. This repository holds the
engine the app will use: it knows where the sun is, which side of a street is in
shade at a given minute, and how to walk from A to B with less sun. The pilot
area is Baixa and Alfama in Lisbon.

The shade is calculated, not yet checked on the street. Do not rely on it to
protect you from heat.

## Parts

| Part | What it does |
| --- | --- |
| `crates/shade-core` | Sun position, shade lookup, routing. No file or network access, made to run on a phone |
| `crates/city-builder` | Turns map data into one city pack file, draws and measures results |
| `tools/fetch_city.py` | Downloads open data for an area |

## Try it

You need Rust and Python 3.

```sh
python3 -m venv .venv && . .venv/bin/activate
pip install -r tools/requirements.txt
python tools/fetch_city.py --name "Lisboa: Baixa e Alfama" \
    --bbox=-9.145,38.705,-9.122,38.719 --out data/lisbon

cargo run --release -- build data/lisbon data/lisbon.smpk

# From Rossio to the Alfama viewpoints on a July afternoon
cargo run --release -- route data/lisbon.smpk \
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
without a break, plus extra for changing sides of a street. `--sun-factor` says
how many shaded metres one sunny metre is worth. Motorways, trunk roads and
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
python3 -m unittest discover -s tools
```

## Licences

Code: [AGPL-3.0](LICENSE). Map data is not part of this repository. City packs
contain data © OpenStreetMap contributors, via Overture Maps Foundation
([ODbL](https://opendatacommons.org/licenses/odbl/)), and canopy heights from
Meta and World Resources Institute (CC BY 4.0). Keep the attribution stored in
the pack visible wherever you show it.
