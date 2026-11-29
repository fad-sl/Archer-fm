import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/bots_match_setup_screen.dart';
import 'package:archer_fm/game/settings/graphics_quality.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the map has the four plan biomes', () async {
    final map = await ArenaMap.load();
    final biomes = {
      for (final (x, y) in const [(30.0, 30.0), (30.0, -30.0), (-30.0, 30.0), (-30.0, -30.0)])
        map.biomeAt(x, y),
    };
    expect(biomes, ArenaBiome.values.toSet());
  });

  test('auto graphics drops to low only after sustained slow frames', () {
    GraphicsSettings.quality = GraphicsQuality.auto;
    final q = AdaptiveQuality();
    for (var i = 0; i < 120; i++) {
      q.addFrame(1 / 60);
    }
    expect(q.isLow, isFalse);
    for (var i = 0; i < 20; i++) {
      q.addFrame(0.05); // a short hitch
    }
    expect(q.isLow, isFalse);
    for (var i = 0; i < 100; i++) {
      q.addFrame(0.05);
    }
    expect(q.isLow, isTrue);
  });

  test('manual quality overrides auto and is saved', () async {
    SharedPreferences.setMockInitialValues({});
    await GraphicsSettings.set(GraphicsQuality.low);
    expect(AdaptiveQuality().isLow, isTrue);
    GraphicsSettings.quality = GraphicsQuality.auto;
    await GraphicsSettings.load();
    expect(GraphicsSettings.quality, GraphicsQuality.low);
    await GraphicsSettings.set(GraphicsQuality.high);
    expect(AdaptiveQuality().isLow, isFalse);
    GraphicsSettings.quality = GraphicsQuality.auto;
  });

  testWidgets('pre-match screen lists all four players and heroes',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: BotsMatchSetupScreen()));
    final players = find.byKey(const ValueKey('bots-players'));
    expect(
        find.descendant(of: players, matching: find.byType(Chip)), findsNWidgets(4));
    expect(find.textContaining('أنت ·'), findsOneWidget);
    expect(find.textContaining('بوت 4'), findsOneWidget);
  });
}
