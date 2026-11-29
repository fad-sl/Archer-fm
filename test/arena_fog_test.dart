import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_fog.dart';
import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';
import 'package:archer_fm/arena/arena_minimap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(rootBundle.clear);

  test('fog reveals a circle and remembers it', () {
    final fog = ArenaFog();
    expect(fog.isRevealed(0, 0), isFalse);
    fog.reveal(0, 0, 8);
    expect(fog.isRevealed(0, 0), isTrue);
    expect(fog.isRevealed(30, 30), isFalse);
    final rev = fog.revision;
    fog.reveal(0, 0, 8);
    expect(fog.revision, rev, reason: 'no change, no redraw');
  });

  test('players start with their castle explored and the rest hidden',
      () async {
    final m = ArenaMatch(map: await ArenaMap.load());
    final p1 = m.map.players.first;
    expect(m.fog.isRevealed(p1.castle.centerX, p1.castle.centerY), isTrue);
    final far = m.map.players[2]; // opposite castle
    expect(m.fog.isRevealed(far.castle.centerX, far.castle.centerY), isFalse);
    expect(m.fog.revealedCount, lessThan(m.fog.totalCells ~/ 3));
  });

  test('explored areas stay revealed; enemies only visible nearby', () async {
    final m = ArenaMatch(map: await ArenaMap.load());
    final me = m.localHero;
    final enemy = m.heroes[1];
    expect(m.visibleToLocal(enemy.x, enemy.y), isFalse);
    me
      ..x = 38
      ..y = -38;
    m.update(const Duration(milliseconds: 300));
    expect(m.fog.isRevealed(38, -38), isTrue);
    me
      ..x = 0
      ..y = -33;
    m.update(const Duration(milliseconds: 300));
    expect(m.fog.isRevealed(38, -38), isTrue, reason: 'stays revealed');
    enemy
      ..x = me.x + 3
      ..y = me.y;
    expect(m.visibleToLocal(enemy.x, enemy.y), isTrue);
  });

  testWidgets('minimap tap sends the hero there', (tester) async {
    late ArenaMatch m;
    await tester.runAsync(() async {
      m = ArenaMatch(map: await ArenaMap.load());
    });
    final terrain = ArenaMinimap.buildTerrain(m.map);
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: ArenaMinimap(
          match: m,
          terrain: terrain,
          size: 96,
          onTapWorld: (x, y) => m.moveHeroTo(m.localHero, x, y),
        ),
      ),
    ));
    final box = tester.getTopLeft(find.byKey(const ValueKey('arena-minimap')));
    // Tap near the map centre (world 0, -10).
    await tester.tapAt(box + const Offset(48 + 1, 48 + 10));
    await tester.pump();
    expect(m.localHero.path, isNotEmpty);
  });
}
