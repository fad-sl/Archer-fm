import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_economy.dart';
import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';
import 'package:archer_fm/monsters/monster_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ArenaMatch> newMatch({Map<MonsterType, int>? army}) async =>
      ArenaMatch(
          map: await ArenaMap.load(), localArmy: army, random: math.Random(7));

  void step(ArenaMatch m, double seconds) {
    final ticks = (seconds / 0.1).round();
    for (var i = 0; i < ticks; i++) {
      m.update(const Duration(milliseconds: 100));
    }
  }

  test('every player starts with a free army of 20 beside the castle',
      () async {
    final m = await newMatch();
    for (final p in m.map.players) {
      final army = m.playerArmies[p.id]!;
      expect(army.aliveCount, 20);
      for (final unit in army.units) {
        final dx = unit.positionX - p.castle.centerX;
        final dy = unit.positionY - p.castle.centerY;
        expect(dx * dx + dy * dy, lessThan(12 * 12));
        expect(m.map.walkableAt(unit.positionX, unit.positionY), isTrue);
      }
    }
  });

  test('chosen starting army must total exactly 20', () async {
    final map = await ArenaMap.load();
    expect(
        () => ArenaMatch(
            map: map, localArmy: {MonsterType.werewolf: 21}),
        throwsArgumentError);
    final m = ArenaMatch(map: map, localArmy: {MonsterType.werewolf: 20});
    expect(m.playerArmies['P1']!.countOf(MonsterType.werewolf), 20);
  });

  test('buying a monster spends resources and spawns at the castle',
      () async {
    final m = await newMatch();
    final before = m.resourcesOf('P1');
    final price = m.monsterPrice(MonsterType.werewolf);
    expect(m.buyMonster('P1', MonsterType.werewolf), isTrue);
    expect(m.resourcesOf('P1'), before - price);
    expect(m.playerArmies['P1']!.aliveCount, 21);
    m.resources['P1'] = 0;
    expect(m.buyMonster('P1', MonsterType.werewolf), isFalse);
  });

  test('resources are capped by carry capacity, which can be upgraded',
      () async {
    final m = await newMatch();
    m.resources['P1'] = 0;
    expect(m.addResources('P1', 9999), ArenaBalance.baseCarryCapacity);
    final cost = m.carryUpgradeCost('P1');
    expect(m.upgradeCarryCapacity('P1'), isTrue);
    expect(m.capacityOf('P1'),
        ArenaBalance.baseCarryCapacity + ArenaBalance.carryUpgradeStep);
    expect(m.resourcesOf('P1'), ArenaBalance.baseCarryCapacity - cost);
    expect(m.carryUpgradeCost('P1'), greaterThan(cost));
  });

  test('a dead hero loses 20% of current resources', () async {
    final m = await newMatch();
    final hero = m.heroes[1];
    m.resources[hero.ownerId] = 200;
    m.localHero
      ..x = hero.x
      ..y = hero.y - 1;
    hero.health = 1;
    for (final unit in m.playerArmies[hero.ownerId]!.units) {
      unit.applyDamage(unit.health);
    }
    m.update(const Duration(milliseconds: 50));
    expect(m.attackWithHero(m.localHero, step: 0), isTrue);
    expect(hero.isAlive, isFalse);
    expect(m.resourcesOf(hero.ownerId), 160);
  });

  test('mines: 10 s capture, contested pause, production must be collected',
      () async {
    final m = await newMatch();
    expect(m.mines.length, 8, reason: "plan: eight neutral mines");
    expect(m.mines.map((x) => x.size).toSet(), MineSize.values.toSet());
    final mine = m.mines.firstWhere((x) => x.size == MineSize.small);
    final me = m.localHero;
    final rival = m.heroes[1];
    // Keep everyone else far away.
    for (final h in m.heroes) {
      h.x = -46;
      h.y = -46;
    }
    // Keep every army out of the way and the capturing hero alive.
    for (final army in m.playerArmies.values) {
      for (final u in army.units) {
        u.applyDamage(u.health);
      }
    }
    me
      ..x = mine.x
      ..y = mine.y
      ..protectionRemaining = 999;
    step(m, 5);
    rival
      ..x = mine.x
      ..y = mine.y
      ..protectionRemaining = 999; // keep the rival alive while contesting
    step(m, 6);
    expect(mine.ownerId, isNull, reason: 'contested: capture paused');
    rival
      ..x = -46
      ..y = -46;
    step(m, 5.2);
    expect(mine.ownerId, me.ownerId);

    me
      ..x = -46
      ..y = -46;
    m.resources[me.ownerId] = 0;
    step(m, ArenaBalance.mineProduceSeconds + 0.2);
    expect(m.piles, isNotEmpty, reason: 'owned mines produce while away');
    expect(m.resourcesOf(me.ownerId), 0, reason: 'not auto-deposited');
    final pile = m.piles.first;
    me
      ..x = pile.x
      ..y = pile.y;
    m.update(const Duration(milliseconds: 100));
    expect(m.resourcesOf(me.ownerId), pile.amount);
  });

  test('crystals rebuild in own territory with rising cost, max seven',
      () async {
    final m = await newMatch();
    m.resources['P1'] = 500;
    expect(m.rebuildCrystal('P1'), isNull, reason: 'already seven');
    final lost = m.map.crystalsOf('P1').first;
    lost.applyDamage(lost.maxHealth);
    m.update(const Duration(milliseconds: 50));
    expect(m.aliveCrystalsCount('P1'), 6);
    final first = m.rebuildCost('P1');
    final rebuilt = m.rebuildCrystal('P1');
    expect(rebuilt, isNotNull);
    expect(m.aliveCrystalsCount('P1'), 7);
    expect(m.resourcesOf('P1'), 500 - first);
    expect(m.rebuildCost('P1'), greaterThan(first));
    expect(m.map.walkableAt(rebuilt!.x, rebuilt.y), isFalse,
        reason: 'the new crystal blocks its footprint');
  });

  test('a fallen castle returns with the first rebuilt crystal', () async {
    final m = await newMatch();
    for (final c in m.map.crystalsOf('P2').toList()) {
      c.applyDamage(c.maxHealth);
    }
    m.update(const Duration(milliseconds: 50));
    expect(m.isCastleDestroyed('P2'), isTrue);
    m.resources['P2'] = 400;
    expect(m.rebuildCrystal('P2'), isNotNull);
    expect(m.isCastleDestroyed('P2'), isFalse);
  });

  test('army units do not attack their own hero or crystals', () async {
    final m = await newMatch();
    step(m, 5);
    for (final unit in m.playerArmies['P1']!.units) {
      if (unit.targetId == null) continue;
      for (final own in ['hero:P1', 'crystal:P1-', 'army:P1']) {
        expect(unit.targetId!.startsWith(own), isFalse,
            reason: '${unit.id} targets ${unit.targetId}');
      }
      expect(unit.targetId!.startsWith('camp-anchor:'), isFalse);
    }
    expect(m.localHero.health, m.localHero.maxHealth);
  });

  test('a 30-second match with four armies simulates quickly', () async {
    final m = await newMatch();
    final sw = Stopwatch()..start();
    step(m, 30);
    expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('crystals start with the plan HP values', () async {
    final m = await newMatch();
    for (final p in m.map.players) {
      final hp = m.map.crystalsOf(p.id).map((c) => c.maxHealth).toList()
        ..sort();
      expect(hp, [500, 700, 900, 1200, 1500, 1800, 2200]);
      final heart = m.map.crystalsOf(p.id).firstWhere((c) => c.tier == 'heart');
      expect(heart.maxHealth, 2200, reason: 'strongest authored crystal');
    }
  });

  test('armies come back to defend their crystals', () async {
    final m = await newMatch();
    final crystal = m.map.crystalsOf('P1').first;
    final intruder = m.heroes[2]
      ..x = crystal.x + 2
      ..y = crystal.y
      ..protectionRemaining = 999;
    // Send P1's hero (and so its army) far away.
    m.localHero
      ..x = 30
      ..y = 30;
    for (final u in m.playerArmies['P1']!.units) {
      u.positionX = crystal.x + 20;
      u.positionY = crystal.y;
    }
    step(m, 0.2);
    final defenders = m.playerArmies['P1']!.units
        .where((u) => u.targetId == intruder.id || u.targetId == 'hero:P3');
    expect(defenders, isNotEmpty);
  });
}
