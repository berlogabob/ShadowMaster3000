import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadowmaster/design/design.dart';

import '../../tool/design_tokens_gen.dart';
import 'support/frame.dart';

void main() {
  test('tokens.g.dart was generated from the current tokens.json', () {
    expect(
      File('lib/design/tokens.g.dart').readAsStringSync(),
      generateTokensDart(readJson('design/tokens/tokens.json')),
      reason: 'run: dart run tool/design_tokens_gen.dart',
    );
  });

  test('the FigCraft file was built from the current specs and tokens', () {
    final run = Process.runSync('python3', [
      'design/figcraft/build.py',
      'audit',
    ]);
    expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
  });

  test('screens take colours, type, spacing and shape from tokens', () {
    final raw = {
      'colour': RegExp(r'\bColor\(0x|\bColors\.'),
      'font size': RegExp(r'\bfont(Size: \d|Weight:)'),
      'padding': RegExp(r'EdgeInsets\.\w+\([^)]*\b[1-9]'),
      'spacing': RegExp(r'\b(spacing|runSpacing): \d*[1-9]'),
      'gap': RegExp(r'SizedBox\((width|height): \d'),
      'corner radius': RegExp(r'\bRadius\.circular\(\d'),
    };
    final found = <String>[
      for (final file in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>())
        if (!file.path.endsWith('tokens.g.dart'))
          for (final (i, line) in file.readAsLinesSync().indexed)
            for (final MapEntry(key: what, value: pattern) in raw.entries)
              if (pattern.hasMatch(line))
                '${file.path}:${i + 1}: raw $what: ${line.trim()}',
    ];
    expect(found, isEmpty);
  });

  test('text has 4.5:1 contrast and map marks 3:1, in both themes', () {
    const text = {
      'onSurface': ['surface', 'surfaceContainerLow', 'surfaceContainerHigh'],
      'onSurfaceVariant': [
        'surface',
        'surfaceContainerLow',
        'surfaceContainerHigh',
      ],
      'primary': ['surface', 'surfaceContainerLow'],
      'error': ['surface'],
      'onPrimaryContainer': ['primaryContainer'],
      'onPrimary': ['primary'],
      'onSecondaryContainer': ['secondaryContainer'],
      'onInverseSurface': ['inverseSurface'],
      'onPin': ['pin'],
    };
    // Sun and tree colours are paler than 3:1 in the light theme. The words
    // next to every route say how much of it is in the sun.
    const marks = {
      'lightBuilding': ['mapGround'],
      'lightNight': ['mapGround'],
      'pin': ['routeHalo'],
      'here': ['routeHalo'],
    };
    final low = <String>[];
    for (final brightness in Brightness.values) {
      final theme = shadowTheme(brightness);
      final colours = tokenColours(
        theme.colorScheme,
        theme.extension<MapColors>()!,
      );
      for (final (pairs, least) in [(text, 4.5), (marks, 3.0)]) {
        for (final MapEntry(key: ink, value: grounds) in pairs.entries) {
          for (final ground in grounds) {
            final a = colours[ink]!.computeLuminance() + 0.05;
            final b = colours[ground]!.computeLuminance() + 0.05;
            final ratio = a > b ? a / b : b / a;
            if (ratio < least) {
              low.add(
                '${brightness.name}: $ink on $ground '
                '${ratio.toStringAsFixed(2)}',
              );
            }
          }
        }
      }
    }
    expect(low, isEmpty);
  });
}
