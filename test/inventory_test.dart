import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/game/inventory/equipment.dart';
import 'package:archer_fm/game/inventory/inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog covers six slots and the twelve hero weapons', () {
    expect(equipmentCatalog.map((t) => t.slot).toSet(),
        EquipmentSlot.values.toSet());
    expect(
        equipmentCatalog.where((t) => t.slot == EquipmentSlot.weapon).length,
        12);
    expect(Rarity.values.length, 5);
  });

  test('starter inventory equips each hero with its first weapon', () {
    final inv = Inventory.starter(random: math.Random(1));
    for (final hero in ['ranger', 'flame', 'shadow', 'storm']) {
      expect(inv.equippedItem(hero, EquipmentSlot.weapon), isNotNull);
    }
    expect(inv.accountPower, greaterThan(0));
  });

  test('duplicates become slot materials', () {
    final inv = Inventory();
    expect(inv.addItem('ring_copper', Rarity.rare), isNotNull);
    final converted = <UpgradeMaterial, int>{};
    expect(inv.addItem('ring_copper', Rarity.rare, converted), isNull);
    expect(inv.items.length, 1);
    expect(inv.materialOf(UpgradeMaterial.jewelShard),
        EquipmentBalance.duplicateMaterials(Rarity.rare));
    expect(converted[UpgradeMaterial.jewelShard], isNotNull);
    // Different rarity is a new item.
    expect(inv.addItem('ring_copper', Rarity.epic), isNotNull);
  });

  test('upgrade needs coins and its own material, caps at 40', () {
    final inv = Inventory();
    final item = inv.addItem('helm_iron', Rarity.common)!;
    expect(inv.upgrade(item.uid), InventoryResult.notEnoughCoins);
    inv.coins = 1 << 30;
    expect(inv.upgrade(item.uid), InventoryResult.notEnoughMaterials);
    inv.materials[UpgradeMaterial.weaponShard] = 999;
    expect(inv.upgrade(item.uid), InventoryResult.notEnoughMaterials,
        reason: 'helmets use armor shards, not weapon shards');
    inv.materials[UpgradeMaterial.armorShard] = 1 << 20;
    final before = item.health;
    expect(inv.upgrade(item.uid), InventoryResult.ok);
    expect(item.level, 2);
    expect(item.health, greaterThan(before));
    while (inv.upgrade(item.uid) == InventoryResult.ok) {}
    expect(item.level, EquipmentBalance.maxLevel);
    expect(inv.upgrade(item.uid), InventoryResult.maxLevel);
  });

  test('sell gives coins but equipped items cannot be sold', () {
    final inv = Inventory();
    final item = inv.addItem('boots_guard', Rarity.epic)!;
    inv.equip('flame', item.uid);
    expect(inv.sell(item.uid), InventoryResult.equipped);
    inv.equipped['flame']!.clear();
    expect(inv.sell(item.uid), InventoryResult.ok);
    expect(inv.coins, EquipmentBalance.sellPrice(Rarity.epic, 1));
    expect(inv.items, isEmpty);
  });

  test('weapons are equipped only by their own hero', () {
    final inv = Inventory();
    final bow = inv.addItem('ranger_longbow', Rarity.rare)!;
    expect(inv.equip('flame', bow.uid), InventoryResult.wrongHero);
    expect(inv.equip('ranger', bow.uid), InventoryResult.ok);
    final ring = inv.addItem('ring_shadow', Rarity.common)!;
    expect(inv.equip('ranger', ring.uid), InventoryResult.ok);
    expect(inv.equip('storm', ring.uid), InventoryResult.ok);
    expect(inv.equippedItem('ranger', EquipmentSlot.ring), isNull,
        reason: 'an item is worn by one hero at a time');
  });

  test('chests cost coins and contain only equipment', () {
    final inv = Inventory(random: math.Random(7));
    expect(inv.buyChest(ChestType.golden).$1, InventoryResult.notEnoughCoins);
    inv.coins = ChestType.golden.price;
    final (result, reward) = inv.buyChest(ChestType.golden);
    expect(result, InventoryResult.ok);
    expect(inv.coins, 0);
    final total = reward!.items.length +
        (reward.convertedDuplicates.isEmpty ? 0 : 1);
    expect(total, greaterThan(0));
    expect(reward.items.every((i) => i.rarity != Rarity.common), isTrue,
        reason: 'golden chests never drop common items');
  });

  test('match reward keeps coins on a loss and adds a chest on a win', () {
    final inv = Inventory(random: math.Random(3));
    final loss = inv.grantMatchReward(score: 300, won: false);
    expect(loss.coins, 170);
    expect(loss.chest, isNull);
    final win = inv.grantMatchReward(score: 0, won: true);
    expect(win.coins, 20);
    expect(win.chest, isNotNull);
    expect(inv.coins, 190);
  });

  test('inventory survives a save and reload', () async {
    SharedPreferences.setMockInitialValues({});
    final store = InventoryStore(random: math.Random(2));
    final inv = await store.load();
    final item = inv.addItem('neck_moon', Rarity.legendary)!;
    inv.equip('shadow', item.uid);
    inv.materials[UpgradeMaterial.jewelShard] = 9;
    await store.save(inv);

    final again = await store.load();
    expect(again.coins, inv.coins);
    expect(again.materialOf(UpgradeMaterial.jewelShard), 9);
    expect(again.equippedItem('shadow', EquipmentSlot.necklace)?.templateId,
        'neck_moon');
    final next = again.addItem('neck_amber', Rarity.common)!;
    expect(again.items.where((i) => i.uid == next.uid).length, 1,
        reason: 'ids keep increasing after reload');
  });

  test('corrupt save falls back to a starter inventory', () async {
    SharedPreferences.setMockInitialValues({InventoryStore.key: '{bad'});
    final inv = await InventoryStore().load();
    expect(inv.items.length, 4);
  });
}
