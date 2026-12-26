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
List<FrameText> frameTexts(Map<String, Object?> spec, Brightness brightness) {
  final colours = _colours(brightness);
  final out = <FrameText>[];
  void add(Object? text, String style, String colour) {
    if (text == null) return;
    // The same values in Material 3, so the screen cannot tell them apart.
    if (style == 'labelLarge') style = 'titleSmall';
    out.add((
      text: '$text',
      style: style,
      colour: _colourName(colours[colour], colours),
    ));
  }

  void walk(Object? node) {
    if (node is List) return node.forEach(walk);
    if (node is! Map) return;
    switch (node['t']) {
      case 'text':
        add(node['v'], node['style'] as String, node['color'] as String);
      case 'when':
        add(node['day'], 'labelLarge', 'onSurface');
        add(node['time'], 'labelLarge', 'onSurface');
        add(node['now'], 'labelLarge', 'onSurface');
      case 'searchbar':
        add(node['v'], 'bodyLarge', 'onSurfaceVariant');
      case 'ends':
        for (final (letter, name, hint) in [
          ('A', node['from'], 'Откуда'),
          ('B', node['goal'], 'Куда'),
        ]) {
          add(letter, 'titleSmall', 'onPin');
          add(
            name ?? hint,
            'bodyLarge',
            name == null ? 'onSurfaceVariant' : 'onSurface',
          );
        }
      case 'card':
        add(node['v'], 'titleLarge', 'onSurface');
        add(node['second'], 'bodyMedium', 'onSurfaceVariant');
      case 'appbar':
        final field = node['field'] == true;
        add(node['v'], field ? 'bodyLarge' : 'titleLarge', 'onSurface');
        add(node['hint'], 'bodyLarge', 'onSurfaceVariant');
        add(node['action'], 'labelLarge', 'primary');
      case 'item':
        add(node['v'], 'bodyLarge', 'onSurface');
        add(node['second'], 'bodyMedium', 'onSurfaceVariant');
      case 'heading':
        add(node['v'], 'titleSmall', 'primary');
      case 'segmented':
        for (final (i, option) in (node['options'] as List).indexed) {
          final on = i == node['on'];
          add(option, 'labelLarge', on ? 'onSecondaryContainer' : 'onSurface');
        }
      case 'field':
        // The app draws this small label as a scaled down large one.
        add(node['label'], 'bodyLarge', 'onSurfaceVariant');
        add(node['v'], 'bodyLarge', 'onSurface');
      case 'textbutton':
        add(node['v'], 'labelLarge', node['color'] as String? ?? 'primary');
      case 'walkbar':
        add(node['time'], 'titleMedium', 'onSurface');
        add(node['note'], 'bodySmall', 'onSurfaceVariant');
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
      case 'map' || 'panel' || 'gap' || 'col' || 'row' || 'icon' || 'divider':
        break;
      case final other:
        throw ArgumentError('frameTexts does not know $other');
    }
    walk(node['c']);
  }

  walk(spec['c']);
  for (final words in spec['menu'] as List? ?? const []) {
    add(words, 'labelLarge', 'onSurface');
  }
  add(spec['snackbar'], 'bodyMedium', 'onInverseSurface');
  return out;
}

Map<String, Color> _colours(Brightness brightness) {
  final theme = shadowTheme(brightness);
  return tokenColours(theme.colorScheme, theme.extension<MapColors>()!);
}

/// The first of the roles with this value. The screen cannot tell them apart.
String _colourName(Color? c, Map<String, Color> colours) =>
    colours.entries.where((e) => e.value == c).firstOrNull?.key ??
    '$c, which is no token';

/// The hint of a field stays in place, unseen, when something is typed.
bool _faded(Element e) =>
    e.findAncestorWidgetOfExactType<FadeTransition>()?.opacity.value == 0;

/// The texts on the screen of the test, in the same form.
List<FrameText> screenTexts(Brightness brightness) {
  final colours = _colours(brightness);
  final styles = tokenStyles(shadowTheme(brightness).textTheme);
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
          when !_isIcon(span.toPlainText()) && !_faded(e))
        if (span.style ?? span.children?.firstOrNull?.style case final style?)
          (
            text: span.toPlainText(),
            style: styleName(style),
            colour: _colourName(style.color, colours),
          ),
    for (final e in find.byType(EditableText).evaluate())
      if (e.widget as EditableText case final field
          when field.controller.text.isNotEmpty)
        (
          text: field.controller.text,
          style: styleName(field.style),
          colour: _colourName(field.style.color, colours),
        ),
  ];
}

bool _isIcon(String text) => text.runes.every((r) => r >= 0xE000);
