// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/theme/app_theme.dart';
import 'package:itinerea/core/theme/font_licenses.dart';
import 'package:material_ui/material_ui.dart';

/// Contrast ratio of two colours (WCAG 2.1).
double _contrast(Color a, Color b) {
  double luminance(Color color) {
    double channel(double value) => value <= 0.03928
        ? value / 12.92
        : pow((value + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * channel(color.r) +
        0.7152 * channel(color.g) +
        0.0722 * channel(color.b);
  }

  final la = luminance(a);
  final lb = luminance(b);
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    group('$name theme (docs/DESIGN.md)', () {
      final scheme = theme.colorScheme;
      final extra = theme.extension<ItinereaColors>()!;

      test('texts reach a contrast of 4.5 on their background', () {
        final pairs = <String, (Color, Color)>{
          'text on background': (
            scheme.onSurface,
            theme.scaffoldBackgroundColor,
          ),
          'text on surface': (scheme.onSurface, scheme.surface),
          'secondary text on surface': (
            scheme.onSurfaceVariant,
            scheme.surface,
          ),
          'secondary text on background': (
            scheme.onSurfaceVariant,
            theme.scaffoldBackgroundColor,
          ),
          'accent on surface': (scheme.primary, scheme.surface),
          'text on accent': (scheme.onPrimary, scheme.primary),
          'text on soft accent': (
            scheme.onPrimaryContainer,
            scheme.primaryContainer,
          ),
          'error on surface': (scheme.error, scheme.surface),
          'text on soft error': (
            scheme.onErrorContainer,
            scheme.errorContainer,
          ),
          'warning on surface': (extra.warning, scheme.surface),
          'text on warning band': (
            extra.onWarningContainer,
            extra.warningContainer,
          ),
          'offline on surface': (extra.offline, scheme.surface),
          'done on surface': (extra.done, scheme.surface),
        };
        for (final MapEntry(key: pair, value: (foreground, background))
            in pairs.entries) {
          expect(
            _contrast(foreground, background),
            greaterThanOrEqualTo(4.5),
            reason: pair,
          );
        }
      });

      test('borders of controls reach a contrast of 3', () {
        expect(
          _contrast(scheme.outline, scheme.surface),
          greaterThanOrEqualTo(3),
        );
      });

      // Material draws a field in error with other colours under the pointer.
      // With a text the label is above it, in a style of its own.
      for (final (state, text, hovered, focused) in [
        for (final (name, text) in [('empty', ''), ('with a text', 'http://')])
          for (final (state, hovered, focused) in [
            ('at rest', false, false),
            ('under the pointer', true, false),
            ('focused', false, true),
            ('focused, under the pointer', true, true),
          ])
            ('$name, $state', text, hovered, focused),
      ]) {
        testWidgets('a field in error is readable $state (T7)', (tester) async {
          final controller = TextEditingController(text: text);
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: TextField(
                  controller: controller,
                  autofocus: focused,
                  decoration: InputDecoration(
                    labelText: 'Label',
                    errorText: 'Problem',
                    suffixIcon: IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.close_rounded),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ),
          );
          if (hovered) {
            final mouse = await tester.createGesture(
              kind: PointerDeviceKind.mouse,
            );
            await mouse.addPointer(
              location: tester.getCenter(find.byType(EditableText)),
            );
          }
          await tester.pumpAndSettle();

          Color textColor(Finder finder) => tester
              .widget<RichText>(
                find.descendant(of: finder, matching: find.byType(RichText)),
              )
              .text
              .style!
              .color!;
          final icon = textColor(find.byIcon(Icons.close_rounded));
          // The state is the one meant: the pointer is over the field.
          expect(icon, hovered ? scheme.onErrorContainer : scheme.error);
          late Color border;
          expect(
            find.byType(InputDecorator),
            paints..something((_, arguments) {
              final paint = arguments.whereType<Paint>().firstOrNull;
              if (paint?.style != PaintingStyle.stroke) return false;
              border = paint!.color;
              return true;
            }),
          );

          for (final (part, color, minimum) in [
            ('label', textColor(find.text('Label')), 4.5),
            ('problem', textColor(find.text('Problem')), 4.5),
            ('icon', icon, 3.0),
            ('border', border, 3.0),
          ]) {
            for (final (place, background) in [
              ('background', theme.scaffoldBackgroundColor),
              ('surface', scheme.surface),
              ('dialog', scheme.surfaceContainerHigh),
            ]) {
              expect(
                _contrast(Color.alphaBlend(color, background), background),
                greaterThanOrEqualTo(minimum),
                reason: '$part on $place',
              );
            }
          }
        });
      }

      test('titles use Manrope and text uses Inter, as variable fonts', () {
        final text = theme.textTheme;

        for (final title in [
          text.headlineSmall,
          text.titleLarge,
          text.titleMedium,
        ]) {
          expect(title!.fontFamily, AppTheme.titleFont);
        }
        for (final body in [
          text.titleSmall,
          text.bodyLarge,
          text.bodySmall,
          text.labelLarge,
          text.labelMedium,
        ]) {
          expect(body!.fontFamily, AppTheme.textFont);
        }
        // The weight is an axis of the font file: it must be set explicitly.
        expect(
          text.titleLarge!.fontVariations,
          contains(const FontVariation('wght', 700)),
        );
        expect(
          text.bodyLarge!.fontVariations,
          contains(const FontVariation('wght', 400)),
        );
      });

      test('follows the type scale', () {
        final text = theme.textTheme;

        expect(text.headlineSmall!.fontSize, 24);
        expect(text.titleLarge!.fontSize, 20);
        expect(text.titleMedium!.fontSize, 17);
        expect(text.titleSmall!.fontSize, 16);
        expect(text.bodyLarge!.fontSize, 15);
        expect(text.bodySmall!.fontSize, 13);
        expect(text.labelMedium!.fontSize, 12);
      });
    });
  }

  group('bundled fonts', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();

    test('are files of the app, declared in the pubspec', () {
      for (final family in [AppTheme.textFont, AppTheme.titleFont]) {
        expect(pubspec, contains('family: $family'));
        expect(File('assets/fonts/$family-Variable.ttf').existsSync(), isTrue);
      }
    });

    test('are never fetched with the google_fonts package', () {
      expect(pubspec.contains('google_fonts'), isFalse);
    });

    test('each comes with the text of its licence, shipped in the app', () {
      expect(bundledFontLicenses.keys, {AppTheme.textFont, AppTheme.titleFont});
      for (final asset in bundledFontLicenses.values) {
        final text = File(asset).readAsStringSync();
        expect(text, contains('SIL Open Font License, Version 1.1'));
        expect(pubspec, contains('- $asset'));
      }
    });
  });
}
