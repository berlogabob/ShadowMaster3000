import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../design/design.dart';
import 'city_map.dart';
import 'engine.dart';
import 'gps.dart';
import 'texts.dart';
import 'walk.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.walk});
  final Walk walk;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  Walk get walk => widget.walk;
  Texts get texts =>
      Texts(Localizations.localeOf(context).languageCode == 'ru');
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

  void _tell(Notice notice) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(texts.notice(notice)),
        duration: const Duration(seconds: 3),
      ),
    );

  void _keepScreenOn(bool on) =>
      // Not available everywhere, and never worth failing for.
      WakelockPlus.toggle(enable: on).catchError((Object _) {});

  Future<Offset?> _whereAmI() async {
    final p = await currentPosition();
    if (!mounted) return null;
    if (p == null) {
      _tell(Notice.noGps);
      return null;
    }
    final city = walk.engine.city;
    final place = city.fromGps(p.latitude, p.longitude);
    if (!city.bounds.inflate(100).contains(place)) {
      _tell(Notice.outside);
      return null;
    }
    return place;
  }

  Future<void> _startHere() async {
    final place = await _whereAmI();
    if (place != null) walk.setStart(place);
  }

  Future<void> _go() async {
    final place = await _whereAmI();
    if (place == null) return;
    walk
      ..setDeparture(null)
      ..setStart(place)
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: walk,
    builder: (context, _) => AnnotatedRegion(
      // There is no app bar to colour the clock and battery of the phone.
      value: Theme.of(context).brightness == Brightness.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(),
              Expanded(child: CityMap(walk: walk)),
              _panel(),
            ],
          ),
        ),
      ),
    ),
  );

  String _two(int n) => n.toString().padLeft(2, '0');

  Widget _header() {
    final t = walk.shownTime;
    final day = '${_two(t.day)}.${_two(t.month)}.${t.year}';
    final hour = '${_two(t.hour)}:${_two(t.minute)}';
    final walking = walk.stage == Stage.walking || walk.stage == Stage.arrived;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: kSpace16,
        vertical: kSpace4,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kSizeMinTapTarget),
        child: walking
            ? Row(
                children: [
                  const Icon(Icons.schedule, size: kIconBase),
                  const SizedBox(width: kSpace8),
                  Text(hour, style: Theme.of(context).textTheme.titleMedium),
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
              )
            : SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: kSpace8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.calendar_today),
                      label: Text(day),
                      onPressed: _pickDay,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.schedule),
                      label: Text(hour),
                      onPressed: _pickTime,
                    ),
                    if (walk.departure != null)
                      ActionChip(
                        label: Text(texts.now),
                        onPressed: () => walk.setDeparture(null),
                      ),
                  ],
                ),
              ),
      ),
    );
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
                  Stage.choosing || Stage.planned => _planning(style),
                  Stage.walking => _walking(style),
                  Stage.arrived => [
                    Text(texts.arrived, style: style.titleLarge),
                  ],
                },
                if (walk.stage != Stage.arrived) ..._shadeControls(style),
                _buttons(),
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

  List<Widget> _planning(TextTheme style) => [
    Row(
      children: [
        Expanded(
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: true, label: Text('A · ${texts.from}')),
              ButtonSegment(value: false, label: Text('B · ${texts.to}')),
            ],
            selected: {walk.choosingStart},
            onSelectionChanged: (chosen) => walk.chooseStart(chosen.first),
          ),
        ),
        const SizedBox(width: kSpace8),
        IconButton(
          tooltip: texts.myPlace,
          onPressed: _startHere,
          icon: const Icon(Icons.my_location),
        ),
      ],
    ),
    const SizedBox(height: kSpace8),
    if (walk.stage == Stage.choosing)
      Text(
        walk.choosingStart ? texts.tapStart : texts.tapGoal,
        style: style.bodyLarge,
      )
    else ...[
      if (walk.light.sunElevation <= 0)
        Text(texts.night, style: _quiet(style.bodyMedium)),
      _RouteRow(name: texts.shortest, route: walk.short!, texts: texts),
      _RouteRow(
        name: texts.shady,
        route: walk.shady!,
        texts: texts,
        strong: true,
      ),
    ],
  ];

  List<Widget> _walking(TextTheme style) {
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
