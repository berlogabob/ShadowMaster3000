# Frame specs

One JSON file in `specs/` is one screen of 390 x 844 in one state. `build.py` draws it twice, Light and Dark.

```json
{ "name": "План · Два пути", "order": 3, "c": [ ...parts ], "snackbar": "...", "after": "another_frame" }
```

- `order` is the place on the page. The first frame starts the prototype.
- `c` holds the parts from top to bottom. Each part is a function of the same name in `build.py`:
  `searchbar`, `ends`, `walkbar` and `appbar` at the top, `panel` with `when`, `card`, `route`, `slider`, `live`,
  `buttons` and `credits` below the map, `item`, `heading`, `segmented`, `field`, `textbutton` and `divider` on the
  other pages. `text`, `icon`, `row`, `col` and `gap` are for the rest. A new one that shows text also needs a line in `frameTexts` in `test/design/support/frame.dart`.
- `map` is the real map of the app in this state, from `maps.json`, which the tests write. It is made of vectors that
  use the colour tokens.
- `to` on a button, the slider or the map is the frame a tap leads to, and so are the other
  keys that end in `To`, such as `closeTo` of `card`. `after` leads there after three seconds.
- `menu` lists the lines of an open menu, and `menuTo` is where a tap on it leads.
- Colours, spacing, radii and type are token names. `parts` of a `route` are metres in the shade of houses, of trees,
  and in the sun.
- A new icon needs a line in `icons.txt`: its name in `Icons` and its code in hex.
- Every frame also needs a state of the app in `test/design/support/states.dart`.
