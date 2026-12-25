import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/design/design.dart';

typedef FrameText = ({String text, String style, String colour});

Map<String, Object?> readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast();

/// Every text a frame shows, as build.py draws it. A new part of build.py that
/// shows text needs a line here.
List<FrameText> frameTexts(Map<String, Object?> spec) {
  final out = <FrameText>[];
  void add(Object? text, String style, String colour) {
    if (text == null) return;
    // The same values in Material 3, so the screen cannot tell them apart.
    if (style == 'labelLarge') style = 'titleSmall';
    out.add((text: '$text', style: style, colour: colour));
  }

  void walk(Object? node) {
    if (node is List) return node.forEach(walk);
    if (node is! Map) return;
    switch (node['t']) {
      case 'text':
        add(node['v'], node['style'] as String, node['color'] as String);
      case 'planbar':
        add(node['day'], 'labelLarge', 'onSurface');
        add(node['time'], 'labelLarge', 'onSurface');
        add(node['now'], 'labelLarge', 'onSurface');
      case 'walkbar':
        add(node['time'], 'titleMedium', 'onSurface');
        add(node['note'], 'bodySmall', 'onSurfaceVariant');
      case 'places':
        String ink(String side) =>
            node['on'] == side ? 'onSecondaryContainer' : 'onSurface';
        add(node['from'], 'labelLarge', ink('from'));
        add(node['to_'], 'labelLarge', ink('to'));
      case 'route':
        final style = node['strong'] == true ? 'titleSmall' : 'bodyMedium';
        add(node['v'], style, 'onSurface');
        add(node['sum'], style, 'onSurface');
      case 'slider':
        add(node['min'], 'bodySmall', 'onSurfaceVariant');
        add(node['max'], 'bodySmall', 'onSurfaceVariant');
      case 'live':
        add(node['v'], 'bodyLarge', 'onSurface');
        add(node['hint'], 'bodySmall', 'onSurfaceVariant');
      case 'buttons':
        for (final button in (node['c'] as List).cast<Map>()) {
          final plain = button['kind'] == 'outlined';
          add(button['v'], 'labelLarge', plain ? 'primary' : 'onPrimary');
        }
        return;
      case 'credits':
        add(node['v'], 'labelSmall', 'onSurfaceVariant');
      case 'map' || 'panel' || 'gap':
        break;
      case final other:
        throw ArgumentError('frameTexts does not know $other');
    }
    walk(node['c']);
  }

  walk(spec['c']);
  add(spec['snackbar'], 'bodyMedium', 'onInverseSurface');
  return out;
}

/// The texts on the screen of the test, in the same form.
List<FrameText> screenTexts(Brightness brightness) {
  final theme = shadowTheme(brightness);
  final colours = tokenColours(
    theme.colorScheme,
    theme.extension<MapColors>()!,
  );
  final styles = tokenStyles(theme.textTheme);
  String colourName(Color? c, String text) {
    // Several roles share a value, so prefer the ones text is drawn in.
    const first = [
      'onSurface',
      'onSurfaceVariant',
      'primary',
      'onPrimary',
      'onSecondaryContainer',
      'onInverseSurface',
    ];
    for (final name in [...first, ...colours.keys]) {
      if (colours[name] == c) return name;
    }
    return '$c, which is no token';
  }

  String styleName(TextStyle s) {
    for (final MapEntry(key: name, value: t) in styles.entries) {
      if (t.fontSize == s.fontSize &&
          t.fontWeight == s.fontWeight &&
          t.letterSpacing == s.letterSpacing &&
          t.fontFamily == s.fontFamily) {
        return name;
      }
    }
    return '$s, which is no token';
  }

  return [
    for (final e in find.byType(RichText).evaluate())
      if ((e.widget as RichText).text case final TextSpan span
          when !_isIcon(span.toPlainText()))
        if (span.style ?? span.children?.firstOrNull?.style case final style?)
          (
            text: span.toPlainText(),
            style: styleName(style),
            colour: colourName(style.color, span.toPlainText()),
          ),
  ];
}

bool _isIcon(String text) => text.runes.every((r) => r >= 0xE000);
