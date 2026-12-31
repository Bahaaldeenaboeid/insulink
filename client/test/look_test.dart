import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/widgets.dart';

import 'fake_server.dart';

/// WCAG contrast: 4.5 is needed for text, 3 for large text and icons.
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  for (final b in Brightness.values) {
    test('text is easy to read in ${b.name} mode', () {
      final t = appTheme(b), c = t.colorScheme;
      for (final (name, ink, paper) in [
        ('page', c.onSurface, t.scaffoldBackgroundColor),
        ('card', c.onSurface, t.cardTheme.color!),
        ('details on a card', c.onSurfaceVariant, t.cardTheme.color!),
        ('links and icons', c.primary, t.scaffoldBackgroundColor),
        ('button', c.onPrimary, c.primary),
        ('soft button', c.onSecondaryContainer, c.secondaryContainer),
        ('error', c.error, t.scaffoldBackgroundColor),
        ('hour with an abnormal reading', c.onError, c.error),
        ('new notification', c.primary, t.cardTheme.color!),
        ('critical notification', c.error, t.cardTheme.color!),
        ('filled in by AI', c.onSurface, c.secondaryContainer),
        ('alarm problem', c.onSurface, c.errorContainer),
      ]) {
        expect(contrast(ink, paper), greaterThan(4.5), reason: '$name $ink on $paper');
      }
      expect(contrast(c.primary, c.surfaceContainerHighest), greaterThan(3), reason: 'filled and empty hours');
    });
  }

  testWidgets('light and dark mode are switched by hand and remembered', (t) async {
    final server = FakeServer();
    await t.runAsync(() => server.signedIn());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await t.pumpAndSettle();
    Brightness now() => Theme.of(t.element(find.byType(Scaffold).first)).brightness;
    expect(now(), Brightness.light); // follows the phone
    await t.tap(find.byTooltip('الوضع الداكن'));
    await t.pumpAndSettle();
    expect(now(), Brightness.dark);
    expect(server.store.values['theme'], 'dark');

    final again = FakeServer()..store.values['theme'] = 'dark';
    await t.runAsync(() => again.signedIn());
    await t.pumpWidget(InsulinkApp(key: UniqueKey(), state: again.state));
    await t.pumpAndSettle();
    expect(now(), Brightness.dark);
    await t.tap(find.byTooltip('الوضع الفاتح'));
    await t.pumpAndSettle();
    expect(now(), Brightness.light);
  });
}
