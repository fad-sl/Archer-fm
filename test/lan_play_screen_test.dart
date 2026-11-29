import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/game/match/lan_play_screen.dart';
import 'package:archer_fm/game/match/match_loadout_screen.dart';

void main() {
  testWidgets('match screen opens the hotspot page', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MatchLoadoutScreen()));
    await tester.tap(find.byKey(const ValueKey('open-lan-play')));
    await tester.pumpAndSettle();
    expect(find.byType(LanPlayScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('lan-host')), findsOneWidget);
    expect(find.byKey(const ValueKey('lan-scan')), findsOneWidget);
  });
}
