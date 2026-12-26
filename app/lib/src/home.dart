import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../design/design.dart';
import 'app_data.dart';
import 'city_map.dart';
import 'engine.dart';
import 'favourites_page.dart';
import 'gps.dart';
import 'places.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'texts.dart';
import 'walk.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.data});
  final AppData data;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  AppData get data => widget.data;
  Walk get walk => data.walk;
  Texts get texts => Texts.of(context);
  final _map = GlobalKey<CityMapState>();

  /// The place whose card is open.
  Place? _picked;
  StreamSubscription<void>? _gps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    walk.onNotice = _tell;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gps?.cancel();
    super.dispose();
  }

  /// The phone was in a pocket or another app was open: the sun has moved.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    walk.stage == Stage.walking ? walk.lookAgain() : walk.refreshLight();
  }

  void _tell(Notice notice) => tell(context, texts.notice(notice));

  void _keepScreenOn(bool on) =>
      // Not available everywhere, and never worth failing for.
      WakelockPlus.toggle(enable: on).catchError((Object _) {});

  /// [quietly]: do not complain if the walker keeps the location private.
  Future<Place?> _whereAmI({bool quietly = false}) async {
    final p = await currentPosition();
    if (!mounted) return null;
    if (p == null) {
      if (!quietly) _tell(Notice.noGps);
      return null;
    }
    final place = Place(
      name: '',
      latitude: p.latitude,
      longitude: p.longitude,
      kind: PlaceKind.here,
    );
    if (data.covers(place)) return place;
    _tell(Notice.outside);
    return null;
  }

  Future<void> _locate() async {
    final place = await _whereAmI();
    if (place != null) _show(place);
  }

  /// Opens the card of a place and moves the map to it.
  void _show(Place place) {
    if (!mounted) return;
    setState(() => _picked = place);
    _map.currentState?.show([data.onMap(place)]);
  }

  void _tapMap(Offset at, double reach) {
    if (walk.stage == Stage.walking || walk.stage == Stage.arrived) return;
    double away(Place p) => (data.onMap(p) - at).distance;
    final near = [
      for (final p in data.favourites.all)
        if (away(p) <= reach) p,
    ]..sort((a, b) => away(a).compareTo(away(b)));
    final (:latitude, :longitude) = walk.engine.city.toGps(at);
    final place = near.firstOrNull ?? data.places.at(latitude, longitude);
    setState(() => _picked = place);
  }

  Future<Place?> _search(String hint, {bool offerHere = false}) =>
      Navigator.push<Place>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              SearchPage(data: data, hint: hint, offerHere: offerHere),
        ),
      );

  Future<void> _find() async {
    final place = await _search(texts.findPlace);
    if (place != null) _show(place);
  }

  Future<void> _findEnd({required bool start}) async {
    var place = await _search(start ? texts.from : texts.to, offerHere: start);
    if (place?.kind == PlaceKind.here) place = await _whereAmI();
    if (place != null) _setEnd(place, start: start);
  }

  Future<void> _openFavourites() async {
    final place = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => FavouritesPage(data: data)),
    );
    if (place != null) _show(place);
  }

  void _openSettings() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => SettingsPage(data: data)),
  );

  void _setEnd(Place place, {required bool start}) {
    if (!mounted) return;
    setState(() => _picked = null);
    start
        ? walk.setStart(data.onMap(place), texts.placeName(place))
        : walk.setGoal(data.onMap(place), texts.placeName(place));
    if (walk.shady case final route? when walk.stage == Stage.planned) {
      final points = route.lines;
      _map.currentState?.show([
        walk.from!,
        walk.to!,
        for (var i = 0; i + 1 < points.length; i += 2)
          Offset(points[i], points[i + 1]),
      ]);
    }
  }

  /// Most walks start where the walker is, so try that first.
  Future<void> _toHere(Place place) async {
    _setEnd(place, start: false);
    if (walk.from != null) return;
    final here = await _whereAmI(quietly: true);
    // The walker may have chosen something meanwhile.
    if (here != null && walk.from == null && walk.to != null) {
      _setEnd(here, start: true);
    }
  }

  Future<void> _bookmark(Place place) async {
    if (data.favourites.find(place) case final saved?) {
      final after = await editPlace(context, data, saved);
      if (mounted) setState(() => _picked = after);
      return;
    }
    final saved = Place(
      name: texts.placeName(place),
      latitude: place.latitude,
      longitude: place.longitude,
    );
    data.favourites.add(saved);
    setState(() => _picked = saved);
    tell(
      context,
      texts.saved,
      action: SnackBarAction(
        label: texts.edit,
        onPressed: () => _bookmark(saved),
      ),
    );
  }

  Future<void> _go() async {
    final place = await _whereAmI();
    if (place == null) return;
    walk
      ..setDeparture(null)
      ..setStart(data.onMap(place), texts.myPlace)
      ..start(trial: false);
    if (walk.stage != Stage.walking) return;
    _keepScreenOn(true);
    await _gps?.cancel();
    _gps = positions().listen(
      (p) => walk.moveTo(walk.engine.city.fromGps(p.latitude, p.longitude)),
      onError: (Object _) => _tell(Notice.noGps),
    );
  }

  void _stop() {
    _gps?.cancel();
    _keepScreenOn(false);
    walk.stop();
  }

  Future<void> _pickTime() async {
    final shown = walk.shownTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(shown),
    );
    if (picked == null) return;
    walk.setDeparture(
      DateTime(shown.year, shown.month, shown.day, picked.hour, picked.minute),
    );
  }

  Future<void> _pickDay() async {
    final shown = walk.shownTime;
    final picked = await showDatePicker(
      context: context,
      initialDate: shown,
      firstDate: DateTime(shown.year - 1),
      lastDate: DateTime(shown.year + 2),
    );
    if (picked == null) return;
    walk.setDeparture(
      DateTime(picked.year, picked.month, picked.day, shown.hour, shown.minute),
    );
  }

  bool get _walking =>
      walk.stage == Stage.walking || walk.stage == Stage.arrived;

  void _back() {
    if (_picked != null) {
      setState(() => _picked = null);
    } else {
      walk.clear();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([walk, data.favourites]),
    builder: (context, _) => AnnotatedRegion(
      // There is no app bar to colour the clock and battery of the phone.
      value: Theme.of(context).brightness == Brightness.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: PopScope(
        canPop:
            _walking || _picked == null && walk.from == null && walk.to == null,
        onPopInvokedWithResult: (popped, _) => popped ? null : _back(),
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (_walking)
                  _walkBar()
                else if (walk.from == null && walk.to == null)
                  _searchBar()
                else
                  _ends(),
                Expanded(
                  child: CityMap(
                    key: _map,
                    walk: walk,
                    saved: [
                      for (final p in data.favourites.all)
                        if (data.covers(p)) data.onMap(p),
                    ],
                    picked: switch (_picked) {
                      final place? when !_walking => data.onMap(place),
                      _ => null,
                    },
                    onTap: _tapMap,
                    onLocate: _locate,
                  ),
                ),
                _panel(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  String _two(int n) => n.toString().padLeft(2, '0');

  String get _hour =>
      '${_two(walk.shownTime.hour)}:${_two(walk.shownTime.minute)}';

  Widget _walkBar() => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: kSpace16,
      vertical: kSpace4,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kSizeMinTapTarget),
      child: Row(
        children: [
          const Icon(Icons.schedule, size: kIconBase),
          const SizedBox(width: kSpace8),
          Text(_hour, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(width: kSpace12),
          if (walk.trial)
            Expanded(
              child: Text(
                texts.trialNote,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _quiet(Theme.of(context).textTheme.bodySmall),
              ),
            ),
        ],
      ),
    ),
  );

  /// The rounded field at the top.
  Widget _bar({required Widget child}) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: kSpace16,
      vertical: kSpace8,
    ),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(kRadiusExtraLarge),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );

  Widget _searchBar() => _bar(
    child: InkWell(
      onTap: _find,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kSizeSearchBar),
        child: Row(
          children: [
            const SizedBox(width: kSpace16),
            const Icon(Icons.search),
            const SizedBox(width: kSpace12),
            Expanded(
              child: Text(
                texts.findPlace,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _quiet(Theme.of(context).textTheme.bodyLarge),
              ),
            ),
            IconButton(
              tooltip: texts.favourites,
              onPressed: _openFavourites,
              icon: const Icon(Icons.bookmarks),
            ),
            IconButton(
              tooltip: texts.settings,
              onPressed: _openSettings,
              icon: const Icon(Icons.settings),
            ),
            const SizedBox(width: kSpace4),
          ],
        ),
      ),
    ),
  );

  Widget _ends() => _bar(
    child: Row(
      children: [
        Expanded(
          child: Column(
            children: [
              _end('A', walk.from, walk.fromName, texts.from, start: true),
              _end('B', walk.to, walk.toName, texts.to, start: false),
            ],
          ),
        ),
        IconButton(
          tooltip: texts.close,
          onPressed: () {
            setState(() => _picked = null);
            walk.clear();
          },
          icon: const Icon(Icons.close),
        ),
        const SizedBox(width: kSpace4),
      ],
    ),
  );

  Widget _end(
    String letter,
    Offset? place,
    String name,
    String hint, {
    required bool start,
  }) {
    final style = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => _findEnd(start: start),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kSizeMinTapTarget),
        child: Row(
          children: [
            const SizedBox(width: kSpace16),
            CircleAvatar(
              radius: kSizePin / 2,
              backgroundColor: context.mapColors.pin,
              child: Text(
                letter,
                textScaler: TextScaler.noScaling,
                style: style.titleSmall?.copyWith(
                  color: context.mapColors.onPin,
                ),
              ),
            ),
            const SizedBox(width: kSpace12),
            Expanded(
              child: Text(
                place == null ? hint : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: place == null
                    ? _quiet(style.bodyLarge)
                    : style.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The day and hour the shade is shown for.
  Widget _when() {
    final t = walk.shownTime;
    return Wrap(
      spacing: kSpace8,
      children: [
        ActionChip(
          avatar: const Icon(Icons.calendar_today),
          label: Text('${_two(t.day)}.${_two(t.month)}.${t.year}'),
          onPressed: _pickDay,
        ),
        ActionChip(
          avatar: const Icon(Icons.schedule),
          label: Text(_hour),
          onPressed: _pickTime,
        ),
        if (walk.departure != null)
          ActionChip(
            label: Text(texts.now),
            onPressed: () => walk.setDeparture(null),
          ),
      ],
    );
  }

  List<Widget> _card(Place place, TextTheme style) {
    final saved = data.favourites.find(place) != null;
    // The end that is still missing is the likely one.
    final startNext = walk.from == null && walk.to != null;
    void from() => _setEnd(place, start: true);
    void to() => _toHere(place);
    final second = place.note.isNotEmpty
        ? place.note
        : saved || place.kind == PlaceKind.spot || place.kind == PlaceKind.here
        ? place.coordinates
        : texts.kind(place.kind);
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texts.placeName(place), style: style.titleLarge),
                Text(second, style: _quiet(style.bodyMedium)),
              ],
            ),
          ),
          IconButton(
            tooltip: saved ? texts.edit : texts.save,
            onPressed: () => _bookmark(place),
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
          ),
          IconButton(
            tooltip: texts.close,
            onPressed: () => setState(() => _picked = null),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      const SizedBox(height: kSpace8),
      Row(
        children: [
          Expanded(
            child: startNext
                ? FilledButton(onPressed: from, child: Text(texts.fromHere))
                : OutlinedButton(onPressed: from, child: Text(texts.fromHere)),
          ),
          const SizedBox(width: kSpace8),
          Expanded(
            child: startNext
                ? OutlinedButton(onPressed: to, child: Text(texts.toHere))
                : FilledButton(onPressed: to, child: Text(texts.toHere)),
          ),
        ],
      ),
    ];
  }

  TextStyle? _quiet(TextStyle? style) =>
      style?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  Widget _panel() {
    final style = Theme.of(context).textTheme;
    final panel = Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(kRadiusExtraLarge),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          // With large text the panel scrolls, the map stays visible.
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              kSpace16,
              kSpace16,
              kSpace16,
              kSpace12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...switch (walk.stage) {
                  Stage.choosing ||
                  Stage.planned when _picked != null => _card(_picked!, style),
                  Stage.choosing => [
                    Text(
                      walk.to != null
                          ? texts.pickStart
                          : walk.from != null
                          ? texts.pickGoal
                          : texts.tapMap,
                      style: style.bodyLarge,
                    ),
                    const SizedBox(height: kSpace8),
                    _when(),
                  ],
                  Stage.planned => [
                    _when(),
                    ..._routes(style),
                    ..._shadeControls(style),
                    _buttons(),
                  ],
                  Stage.walking => [
                    ..._steps(style),
                    ..._shadeControls(style),
                    _buttons(),
                  ],
                  Stage.arrived => [
                    Text(texts.arrived, style: style.titleLarge),
                    _buttons(),
                  ],
                },
                const SizedBox(height: kSpace8),
                Text(
                  '${texts.calculated}. ${walk.engine.city.attribution}',
                  style: _quiet(style.labelSmall),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The map goes on behind the round corners.
    return ColoredBox(color: context.mapColors.mapGround, child: panel);
  }

  List<Widget> _routes(TextTheme style) => [
    if (walk.light.sunElevation <= 0)
      Text(texts.night, style: _quiet(style.bodyMedium)),
    _RouteRow(name: texts.shortest, route: walk.short!, texts: texts),
    _RouteRow(
      name: texts.shady,
      route: walk.shady!,
      texts: texts,
      strong: true,
    ),
  ];

  List<Widget> _steps(TextTheme style) {
    final route = walk.shady!;
    final current = route.steps.first;
    final next = route.steps.length > 1 ? route.steps[1] : null;
    String line(RouteStep s) => [
      texts.street(s.name, s.kind),
      if (s.side != 'center') texts.side(s.side),
    ].join(', ');
    return [
      Text(line(current), style: style.titleMedium),
      if (next != null)
        Text(
          '${texts.then(current.length)}: ${line(next)}',
          style: _quiet(style.bodyMedium),
        ),
      const SizedBox(height: kSpace4),
      _RouteRow(name: texts.left, route: route, texts: texts, strong: true),
    ];
  }

  List<Widget> _shadeControls(TextTheme style) => [
    Slider(
      value: walk.balance,
      divisions: 20,
      onChanged: walk.setBalance,
      semanticFormatterCallback: (v) => '${(v * 100).round()} %',
    ),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(texts.shorter, style: _quiet(style.bodySmall))),
        const SizedBox(width: kSpace8),
        Flexible(child: Text(texts.maxShade, style: _quiet(style.bodySmall))),
      ],
    ),
    CheckboxListTile(
      value: walk.live,
      onChanged: (v) => walk.setLive(v!),
      title: Text(texts.live, style: style.bodyLarge),
      subtitle: Text(texts.liveHint, style: _quiet(style.bodySmall)),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
    ),
  ];

  Widget _buttons() => switch (walk.stage) {
    Stage.choosing => const SizedBox.shrink(),
    Stage.planned => Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => walk.start(trial: true),
            child: Text(texts.trial),
          ),
        ),
        const SizedBox(width: kSpace8),
        Expanded(
          child: FilledButton(onPressed: _go, child: Text(texts.go)),
        ),
      ],
    ),
    Stage.walking || Stage.arrived => Row(
      children: [
        if (walk.trial && walk.stage == Stage.walking) ...[
          Expanded(
            child: OutlinedButton(
              onPressed: () => walk.trialPause(const Duration(minutes: 30)),
              child: Text(texts.pause),
            ),
          ),
          const SizedBox(width: kSpace8),
        ],
        Expanded(
          child: FilledButton(onPressed: _stop, child: Text(texts.stop)),
        ),
      ],
    ),
  };
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.name,
    required this.route,
    required this.texts,
    this.strong = false,
  });
  final String name;
  final WalkRoute route;
  final Texts texts;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final themed = Theme.of(context).textTheme;
    final style = strong ? themed.titleSmall : themed.bodyMedium;
    final parts = [
      (Light.building, route.building),
      (Light.tree, route.tree),
      (Light.sun, route.sun),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: kSpace4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(name, style: style),
              Text(
                '${texts.minutes(route.seconds)} · ${texts.metres(route.length)}'
                ' · ${texts.inSun(route.sun)}',
                style: style,
              ),
            ],
          ),
          const SizedBox(height: kSpace4),
          ClipRRect(
            borderRadius: BorderRadius.circular(kRadiusExtraSmall),
            child: SizedBox(
              height: strong ? kSizeRouteBarStrong : kSizeRouteBar,
              child: Row(
                children: [
                  for (final (light, metres) in parts)
                    if (metres >= 1)
                      Expanded(
                        flex: metres.round(),
                        child: ColoredBox(
                          color: context.mapColors.of(light),
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
