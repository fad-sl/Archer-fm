import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/bots_match_setup_screen.dart';

void main() {
  testWidgets('setup screen offers four heroes and the plan durations',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: BotsMatchSetupScreen()));
    for (final id in ['ranger', 'flame', 'shadow', 'storm']) {
      expect(find.byKey(ValueKey('bots-hero-$id')), findsOneWidget);
    }
    for (final m in [10, 20, 30, 45, 60]) {
      expect(find.byKey(ValueKey('bots-duration-$m')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('bots-hero-flame')));
    await tester.pump();
    final chip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('bots-hero-flame')));
    expect(chip.selected, isTrue);
    expect(find.byKey(const ValueKey('bots-start')), findsOneWidget);
  });

  testWidgets('army split must total 20 before starting', (tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: BotsMatchSetupScreen()));
    expect(find.text('الجيش المجاني (20 / 20)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('army-plus-werewolf')));
    await tester.pump();
    expect(find.text('الجيش المجاني (20 / 20)'), findsOneWidget,
        reason: 'cannot exceed 20');
    await tester.tap(find.byKey(const ValueKey('army-minus-bogMonster')));
    await tester.pump();
    expect(find.text('الجيش المجاني (19 / 20)'), findsOneWidget);
    final start =
        tester.widget<FilledButton>(find.byKey(const ValueKey('bots-start')));
    expect(start.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('army-plus-werewolf')));
    await tester.pump();
    expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('bots-start')))
            .onPressed,
        isNotNull);
  });
}
