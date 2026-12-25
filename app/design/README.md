# Design system

Material Design 3 with a light and a dark theme. The phone's setting chooses the theme.

| What | Where |
| --- | --- |
| Token values, the only place to edit them | `tokens/tokens.json` |
| Generated Dart, never edited | `../lib/design/tokens.g.dart` |
| Theme | `../lib/design/theme.dart` |
| FigCraft screens and prototype | `figcraft/shadowmaster.figcraft`, format in [SPEC.md](figcraft/SPEC.md) |
| Pictures of the screens, not in git | `render/` |

Colours come from `Theme.of(context).colorScheme`, type from its `textTheme`. `context.mapColors` has what Material
has no role for: the map, the pins, and the four kinds of light. In the light theme, sun, tree and building shade use
the same colours as `crates/city-builder/src/render.rs`.

## Changing the design

Run these in `app/`. FigCraft runs without a window. Set `FIGCRAFT_CLI` if `figcraft-cli` is not in
`/Applications/FigCraft.app`.

**A colour, size or type style, in code:** edit `tokens.json`, then

```sh
dart run tool/design_tokens_gen.dart
python3 design/figcraft/build.py all
```

**A colour, size or type style, in FigCraft:** change the variable or text style, save the file, then

```sh
python3 design/figcraft/build.py pull
dart run tool/design_tokens_gen.dart
python3 design/figcraft/build.py all
```

**A screen:** change the spec in `figcraft/specs/` and the app together. The FigCraft file is output, so layers moved
by hand in it are lost with the next build. It then leaves a copy of your version in `backup/`. If the map got another size or look, first run
`DESIGN_MAPS=1 flutter test test/design/frames_test.dart`.

## What the tests hold together

`flutter test test/design` fails when

- a text, its type style or its colour differs between a frame and the real screen, in either theme,
- the map has another size in a frame than in the app,
- the generated Dart or the FigCraft file is older than its sources,
- a screen uses a raw colour, type size, spacing or corner radius,
- text has too little contrast.

They do not compare positions. For that, run them with `DESIGN_SHOTS=1` and compare `build/design/` with
`design/render/` by eye.
