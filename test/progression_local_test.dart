import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';
import 'package:archer_fm/game/inventory/equipment.dart';
import 'package:archer_fm/game/inventory/inventory.dart';
import 'package:archer_fm/game/inventory/inventory_controller.dart';
import 'package:archer_fm/game/inventory/monster_roster_screen.dart';
import 'package:archer_fm/monsters/monster_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hero level comes from permanent XP, capped at 40', () {
    final inv = Inventory();
    expect(inv.heroLevel('ranger'), 1);
    inv.heroXp['ranger'] = Inventory.xpForLevel(10);
    expect(inv.heroLevel('ranger'), 10);
    inv.heroXp['ranger'] = 1 << 30;
    expect(inv.heroLevel('ranger'), 40);
  });

  test('match reward credits hero XP and category materials', () {
    final inv = Inventory(random: math.Random(1));
    final r = inv.grantMatchReward(
        score: 300, won: false, heroId: 'flame', heroXpEarned: 60);
    expect(r.heroXp, 60);
    expect(r.levelUp, isTrue, reason: 'level 2 needs 6 XP');
    expect(inv.heroLevel('flame'), greaterThan(1));
    expect(inv.materialOf(UpgradeMaterial.monsterEssence), 4);
    expect(inv.materialOf(UpgradeMaterial.leather), 2);
  });

  test('monster types upgrade independently with essence, up to 40', () {
    final inv = Inventory(coins: 1 << 30);
    expect(inv.upgradeMonster('werewolf'), InventoryResult.notEnoughMaterials);
    inv.materials[UpgradeMaterial.monsterEssence] = 1 << 20;
    expect(inv.upgradeMonster('werewolf'), InventoryResult.ok);
    expect(inv.monsterLevel('werewolf'), 2);
    expect(inv.monsterLevel('stoneGolem'), 1);
    while (inv.upgradeMonster('werewolf') == InventoryResult.ok) {}
    expect(inv.monsterLevel('werewolf'), 40);
    expect(inv.upgradeMonster('werewolf'), InventoryResult.maxLevel);
  });

  test('permanent carry capacity needs leather', () {
    final inv = Inventory(coins: 10000);
    expect(inv.upgradeCarry(), InventoryResult.notEnoughMaterials);
    inv.materials[UpgradeMaterial.leather] = 100;
    expect(inv.upgradeCarry(), InventoryResult.ok);
    expect(inv.carryBonus, Inventory.carryPerLevel);
  });

  test('progression survives save and reload', () async {
    SharedPreferences.setMockInitialValues({});
    final store = InventoryStore();
    final inv = await store.load();
    inv
      ..heroXp['storm'] = 500
      ..monsterLevels['bogMonster'] = 7
      ..carryLevel = 3;
    await store.save(inv);
    final again = await store.load();
    expect(again.heroLevel('storm'), inv.heroLevel('storm'));
    expect(again.monsterLevel('bogMonster'), 7);
    expect(again.carryLevel, 3);
  });

  test('in a match the level is fixed; XP is only recorded', () async {
    final m = ArenaMatch(map: await ArenaMap.load(), localHeroLevel: 20);
    expect(m.heroes.every((h) => h.level == 20), isTrue,
        reason: 'bots match the local level');
    expect(m.canUseUltimate(m.localHero, 3), isTrue);
    expect(m.canUseUltimate(m.localHero, 4), isFalse);
    m.grantXp(m.localHero, 100000);
    expect(m.localHero.level, 20);
    expect(m.localHero.xp, 100000);
  });

  test('permanent monster levels and carry bonus reach the match', () async {
    final m = ArenaMatch(
      map: await ArenaMap.load(),
      localMonsterLevels: {MonsterType.werewolf: 11},
      localCarryBonus: 150,
    );
    final mine = m.playerArmies['P1']!.units
        .firstWhere((u) => u.type == MonsterType.werewolf);
    final theirs = m.playerArmies['P2']!.units
        .firstWhere((u) => u.type == MonsterType.werewolf);
    expect(mine.stats.maxHealth, closeTo(theirs.stats.maxHealth * 1.3, 1e-6));
    expect(m.capacityOf('P1'), m.capacityOf('P2') + 150);
  });

  testWidgets('monster roster upgrades a type', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = InventoryController(store: InventoryStore());
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        MaterialApp(home: MonsterRosterScreen(controller: c)));
    await tester.pumpAndSettle();
    await c.mutate((i) {
      i.coins = 5000;
      i.materials[UpgradeMaterial.monsterEssence] = 10;
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('upgrade-monster-stoneGolem')));
    await tester.pumpAndSettle();
    expect(c.inventoryOrNull!.monsterLevel('stoneGolem'), 2);
    expect(find.text('تم التطوير'), findsOneWidget);
  });

  test('heroes upgrade with coins plus emblems, even unused ones', () {
    final inv = Inventory.starter()..coins = 100000;
    expect(inv.upgradeHero('shadow'), InventoryResult.notEnoughMaterials);
    inv.materials[UpgradeMaterial.heroEmblem] = 1000;
    expect(inv.upgradeHero('shadow'), InventoryResult.ok);
    expect(inv.heroLevel('shadow'), 2);
    expect(inv.heroLevel('ranger'), 1);
  });

  test('second and third weapons unlock at hero levels 10 and 20', () {
    final inv = Inventory.starter();
    bool owns(String id) => inv.items.any((i) => i.templateId == id);
    expect(owns('ranger_greenbow'), isTrue);
    expect(owns('ranger_longbow'), isFalse);
    inv.heroXp['ranger'] = Inventory.xpForLevel(10);
    inv.grantUnlockedWeapons('ranger');
    expect(owns('ranger_longbow'), isTrue);
    expect(owns('ranger_twinshot'), isFalse);
    final r = inv.grantMatchReward(
        score: 0,
        won: false,
        heroId: 'ranger',
        heroXpEarned: Inventory.xpForLevel(20));
    expect(r.levelUp, isTrue);
    expect(owns('ranger_twinshot'), isTrue);
  });
}
