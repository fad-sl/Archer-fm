import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../heroes/hero_roster.dart';
import 'equipment.dart';

enum ChestType { wooden, silver, golden }

extension ChestInfo on ChestType {
  String get nameAr => const {
        ChestType.wooden: 'صندوق خشبي',
        ChestType.silver: 'صندوق فضي',
        ChestType.golden: 'صندوق ذهبي',
      }[this]!;

  /// Provisional coin price.
  int get price => const [120, 400, 1200][index];

  int get itemCount => const [1, 2, 3][index];

  /// Relative weights for common..mythic.
  List<int> get rarityWeights => const [
        [70, 24, 5, 1, 0],
        [35, 40, 18, 6, 1],
        [0, 35, 40, 20, 5],
      ][index];
}

enum InventoryResult {
  ok,
  notEnoughCoins,
  notEnoughMaterials,
  maxLevel,
  unknownItem,
  equipped,
  wrongHero,
}

/// What a chest or reward produced.
class ChestReward {
  ChestReward(this.items, this.convertedDuplicates);

  /// New items added to the inventory.
  final List<EquipmentItem> items;

  /// Duplicates turned into materials.
  final Map<UpgradeMaterial, int> convertedDuplicates;
}

class MatchReward {
  const MatchReward({
    required this.coins,
    this.chest,
    this.heroXp = 0,
    this.levelUp = false,
    this.materials = const {},
  });
  final int coins;
  final ChestReward? chest;
  final int heroXp;
  final bool levelUp;
  final Map<UpgradeMaterial, int> materials;
}

/// The player's permanent equipment, materials and coins.
///
/// This is the local (device) copy. Cloud sync belongs to the account layer.
class Inventory {
  Inventory({
    this.coins = 0,
    Map<UpgradeMaterial, int>? materials,
    List<EquipmentItem>? items,
    Map<String, Map<EquipmentSlot, String>>? equipped,
    math.Random? random,
    int nextId = 1,
    Map<String, int>? heroXp,
    Map<String, int>? monsterLevels,
    this.carryLevel = 0,
  })  : heroXp = heroXp ?? {},
        monsterLevels = monsterLevels ?? {},
        materials = materials ?? {},
        items = items ?? [],
        equipped = equipped ?? {},
        _random = random ?? math.Random(),
        _nextId = nextId;

  factory Inventory.starter({math.Random? random}) {
    final inv = Inventory(coins: 300, random: random);
    // Every hero starts with its first weapon.
    for (final hero in archerFmHeroes) {
      final item = inv._create(hero.weapons.first.id, Rarity.common);
      inv.items.add(item);
      inv.equipped[hero.id.name] = {EquipmentSlot.weapon: item.uid};
    }
    return inv;
  }

  factory Inventory.fromJson(Map<String, dynamic> json, {math.Random? random}) {
    if (json['schemaVersion'] != 1) {
      throw const FormatException('Unsupported inventory schema.');
    }
    final rawEquipped = (json['equipped'] as Map).cast<String, dynamic>();
    Map<String, int> ints(Object? raw) => raw is Map
        ? {for (final e in raw.entries) e.key as String: e.value as int}
        : {};
    return Inventory(
      heroXp: ints(json['heroXp']),
      monsterLevels: ints(json['monsterLevels']),
      carryLevel: (json['carryLevel'] as int?) ?? 0,
      coins: json['coins'] as int,
      nextId: json['nextId'] as int,
      random: random,
      materials: {
        for (final e in (json['materials'] as Map).entries)
          UpgradeMaterial.values.byName(e.key as String): e.value as int,
      },
      items: [
        for (final raw in json['items'] as List)
          EquipmentItem.fromJson((raw as Map).cast<String, dynamic>()),
      ],
      equipped: {
        for (final e in rawEquipped.entries)
          e.key: {
            for (final s in (e.value as Map).entries)
              EquipmentSlot.values.byName(s.key as String): s.value as String,
          },
      },
    );
  }

  int coins;
  final Map<UpgradeMaterial, int> materials;

  /// Permanent hero experience (plan: hero progression happens outside
  /// matches only and is permanent; level cap 40).
  final Map<String, int> heroXp;

  /// Permanent monster type levels, 1..40, upgraded independently.
  final Map<String, int> monsterLevels;

  /// Permanent carry-capacity upgrades.
  int carryLevel;

  static const int maxHeroLevel = 40;
  static const int maxMonsterLevel = 40;
  static const int maxCarryLevel = 10;
  static const int carryPerLevel = 50;

  /// Cumulative XP to reach [level] (same curve as the match HUD used).
  static int xpForLevel(int level) => 6 * (level - 1) * (level - 1);

  int heroLevel(String heroId) {
    final xp = heroXp[heroId] ?? 0;
    var level = 1;
    while (level < maxHeroLevel && xp >= xpForLevel(level + 1)) {
      level++;
    }
    return level;
  }

  /// Plan: heroes (even unused ones) are upgraded with permanent currency
  /// plus their own material.
  int heroUpgradeCoinCost(int level) => (60 * math.pow(level, 1.3)).round();
  int heroUpgradeEmblemCost(int level) => 1 + level ~/ 5;

  InventoryResult upgradeHero(String heroId) {
    final level = heroLevel(heroId);
    if (level >= maxHeroLevel) return InventoryResult.maxLevel;
    final coinCost = heroUpgradeCoinCost(level);
    final emblems = heroUpgradeEmblemCost(level);
    if (coins < coinCost) return InventoryResult.notEnoughCoins;
    if (materialOf(UpgradeMaterial.heroEmblem) < emblems) {
      return InventoryResult.notEnoughMaterials;
    }
    coins -= coinCost;
    materials[UpgradeMaterial.heroEmblem] =
        materialOf(UpgradeMaterial.heroEmblem) - emblems;
    heroXp[heroId] = xpForLevel(level + 1);
    grantUnlockedWeapons(heroId);
    return InventoryResult.ok;
  }

  /// Plan: each hero has three weapons, one at the start and two unlocked
  /// through progression (here at hero levels 10 and 20).
  static const List<int> weaponUnlockLevels = [1, 10, 20];

  List<EquipmentItem> grantUnlockedWeapons(String heroId) {
    final def = archerFmHeroes.where((h) => h.id.name == heroId).firstOrNull;
    if (def == null) return const [];
    final level = heroLevel(heroId);
    final added = <EquipmentItem>[];
    for (var i = 0; i < def.weapons.length; i++) {
      if (level < weaponUnlockLevels[i]) continue;
      final id = def.weapons[i].id;
      if (items.any((it) => it.templateId == id)) continue;
      final item = addItem(id, Rarity.common);
      if (item != null) added.add(item);
    }
    return added;
  }

  int monsterLevel(String type) => (monsterLevels[type] ?? 1).clamp(1, 40);

  int monsterUpgradeCoinCost(int level) => (40 * math.pow(level, 1.2)).round();
  int monsterUpgradeEssenceCost(int level) => 1 + level ~/ 4;

  InventoryResult upgradeMonster(String type) {
    final level = monsterLevel(type);
    if (level >= maxMonsterLevel) return InventoryResult.maxLevel;
    final coinCost = monsterUpgradeCoinCost(level);
    final essence = monsterUpgradeEssenceCost(level);
    if (coins < coinCost) return InventoryResult.notEnoughCoins;
    if (materialOf(UpgradeMaterial.monsterEssence) < essence) {
      return InventoryResult.notEnoughMaterials;
    }
    coins -= coinCost;
    materials[UpgradeMaterial.monsterEssence] =
        materialOf(UpgradeMaterial.monsterEssence) - essence;
    monsterLevels[type] = level + 1;
    return InventoryResult.ok;
  }

  int get carryBonus => carryLevel * carryPerLevel;
  int get carryUpgradeCoinCost => 100 * (carryLevel + 1);
  int get carryUpgradeLeatherCost => 2 * (carryLevel + 1);

  InventoryResult upgradeCarry() {
    if (carryLevel >= maxCarryLevel) return InventoryResult.maxLevel;
    if (coins < carryUpgradeCoinCost) return InventoryResult.notEnoughCoins;
    if (materialOf(UpgradeMaterial.leather) < carryUpgradeLeatherCost) {
      return InventoryResult.notEnoughMaterials;
    }
    coins -= carryUpgradeCoinCost;
    materials[UpgradeMaterial.leather] =
        materialOf(UpgradeMaterial.leather) - carryUpgradeLeatherCost;
    carryLevel++;
    return InventoryResult.ok;
  }

  final List<EquipmentItem> items;

  /// heroId -> slot -> item uid.
  final Map<String, Map<EquipmentSlot, String>> equipped;
  final math.Random _random;
  int _nextId;

  Map<String, dynamic> toJson() => {
        'schemaVersion': 1,
        'heroXp': heroXp,
        'monsterLevels': monsterLevels,
        'carryLevel': carryLevel,
        'coins': coins,
        'nextId': _nextId,
        'materials': {for (final e in materials.entries) e.key.name: e.value},
        'items': [for (final i in items) i.toJson()],
        'equipped': {
          for (final e in equipped.entries)
            e.key: {for (final s in e.value.entries) s.key.name: s.value},
        },
      };

  int materialOf(UpgradeMaterial m) => materials[m] ?? 0;

  EquipmentItem? itemByUid(String uid) {
    for (final item in items) {
      if (item.uid == uid) return item;
    }
    return null;
  }

  EquipmentItem? equippedItem(String heroId, EquipmentSlot slot) {
    final uid = equipped[heroId]?[slot];
    return uid == null ? null : itemByUid(uid);
  }

  bool isEquipped(String uid) =>
      equipped.values.any((slots) => slots.values.contains(uid));

  EquipmentItem _create(String templateId, Rarity rarity) => EquipmentItem(
      uid: 'it${_nextId++}', templateId: templateId, rarity: rarity);

  /// Adds an item; an exact duplicate (same kind and rarity) becomes
  /// materials instead (plan: duplicates become upgrade materials).
  /// Returns the new item, or null when it was converted.
  EquipmentItem? addItem(String templateId, Rarity rarity,
      [Map<UpgradeMaterial, int>? converted]) {
    final duplicate =
        items.any((i) => i.templateId == templateId && i.rarity == rarity);
    if (duplicate) {
      final material = templateById(templateId).slot.material;
      final amount = EquipmentBalance.duplicateMaterials(rarity);
      materials[material] = materialOf(material) + amount;
      if (converted != null) {
        converted[material] = (converted[material] ?? 0) + amount;
      }
      return null;
    }
    final item = _create(templateId, rarity);
    items.add(item);
    return item;
  }

  Rarity _rollRarity(ChestType chest) {
    final weights = chest.rarityWeights;
    final total = weights.reduce((a, b) => a + b);
    var roll = _random.nextInt(total);
    for (var i = 0; i < weights.length; i++) {
      roll -= weights[i];
      if (roll < 0) return Rarity.values[i];
    }
    return Rarity.common;
  }

  /// Opens a chest without paying (used for match rewards).
  ChestReward openChest(ChestType chest) {
    final added = <EquipmentItem>[];
    final converted = <UpgradeMaterial, int>{};
    for (var i = 0; i < chest.itemCount; i++) {
      final template =
          equipmentCatalog[_random.nextInt(equipmentCatalog.length)];
      final item = addItem(template.id, _rollRarity(chest), converted);
      if (item != null) added.add(item);
    }
    return ChestReward(added, converted);
  }

  (InventoryResult, ChestReward?) buyChest(ChestType chest) {
    if (coins < chest.price) return (InventoryResult.notEnoughCoins, null);
    coins -= chest.price;
    return (InventoryResult.ok, openChest(chest));
  }

  InventoryResult upgrade(String uid) {
    final item = itemByUid(uid);
    if (item == null) return InventoryResult.unknownItem;
    if (item.isMaxLevel) return InventoryResult.maxLevel;
    final coinCost = EquipmentBalance.upgradeCoinCost(item.rarity, item.level);
    final matCost =
        EquipmentBalance.upgradeMaterialCost(item.rarity, item.level);
    final material = item.slot.material;
    if (coins < coinCost) return InventoryResult.notEnoughCoins;
    if (materialOf(material) < matCost) {
      return InventoryResult.notEnoughMaterials;
    }
    coins -= coinCost;
    materials[material] = materialOf(material) - matCost;
    item.level++;
    return InventoryResult.ok;
  }

  InventoryResult sell(String uid) {
    final item = itemByUid(uid);
    if (item == null) return InventoryResult.unknownItem;
    if (isEquipped(uid)) return InventoryResult.equipped;
    items.remove(item);
    coins += EquipmentBalance.sellPrice(item.rarity, item.level);
    return InventoryResult.ok;
  }

  InventoryResult equip(String heroId, String uid) {
    final item = itemByUid(uid);
    if (item == null) return InventoryResult.unknownItem;
    final owner = item.template.heroId;
    if (owner != null && owner.name != heroId) return InventoryResult.wrongHero;
    // An item is worn by one hero at a time.
    for (final slots in equipped.values) {
      slots.removeWhere((_, v) => v == uid);
    }
    (equipped[heroId] ??= {})[item.slot] = uid;
    return InventoryResult.ok;
  }

  Iterable<EquipmentItem> _worn(String heroId) sync* {
    for (final uid in equipped[heroId]?.values ?? const <String>[]) {
      final item = itemByUid(uid);
      if (item != null) yield item;
    }
  }

  int heroGearHealth(String heroId) =>
      _worn(heroId).fold(0, (sum, i) => sum + i.health);

  int heroGearAttack(String heroId) =>
      _worn(heroId).fold(0, (sum, i) => sum + i.attack);

  int heroPower(String heroId) {
    var total = 0;
    for (final uid in equipped[heroId]?.values ?? const <String>[]) {
      total += itemByUid(uid)?.power ?? 0;
    }
    return total;
  }

  /// Plan: show overall account power. Sum of all heroes' equipped gear.
  int get accountPower =>
      archerFmHeroes.fold<int>(0,
          (sum, h) => sum + heroPower(h.id.name) + 25 * heroLevel(h.id.name)) +
      monsterLevels.values.fold<int>(0, (sum, l) => sum + 15 * l) +
      carryLevel * 20;

  /// Permanent currency is earned from the match score (monsters, heroes,
  /// crystals) and kept even on a loss. Winning adds a wooden chest.
  MatchReward grantMatchReward({
    required int score,
    required bool won,
    String? heroId,
    int heroXpEarned = 0,
    int chestsFound = 0,
  }) {
    final positive = math.max(0, score);
    final earned = positive ~/ 2 + 20;
    coins += earned;
    final mats = {
      UpgradeMaterial.monsterEssence: 2 + positive ~/ 150,
      UpgradeMaterial.leather: 1 + positive ~/ 300,
      UpgradeMaterial.heroEmblem: 1 + positive ~/ 200,
    };
    for (final e in mats.entries) {
      materials[e.key] = materialOf(e.key) + e.value;
    }
    var levelUp = false;
    var xp = 0;
    if (heroId != null && heroXpEarned > 0) {
      final before = heroLevel(heroId);
      xp = heroXpEarned;
      heroXp[heroId] = (heroXp[heroId] ?? 0) + xp;
      levelUp = heroLevel(heroId) > before;
      if (levelUp) grantUnlockedWeapons(heroId);
    }
    // A win adds a wooden chest; chests picked up on the map add one each.
    final chestCount = (won ? 1 : 0) + math.max(0, chestsFound);
    ChestReward? chest;
    for (var i = 0; i < chestCount; i++) {
      final opened = openChest(ChestType.wooden);
      chest = chest == null
          ? opened
          : ChestReward([
              ...chest.items,
              ...opened.items
            ], {
              ...chest.convertedDuplicates,
              for (final e in opened.convertedDuplicates.entries)
                e.key: (chest.convertedDuplicates[e.key] ?? 0) + e.value,
            });
    }
    return MatchReward(
      coins: earned,
      chest: chest,
      heroXp: xp,
      levelUp: levelUp,
      materials: mats,
    );
  }
}

/// Device persistence for [Inventory].
class InventoryStore {
  InventoryStore({math.Random? random}) : _random = random;

  static const String key = 'inventory.v1';
  final math.Random? _random;

  Future<Inventory> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return Inventory.starter(random: _random);
    try {
      return Inventory.fromJson(
          (jsonDecode(raw) as Map).cast<String, dynamic>(),
          random: _random);
    } on Object {
      // A corrupt save must not lock the player out.
      return Inventory.starter(random: _random);
    }
  }

  Future<void> save(Inventory inventory) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(inventory.toJson()));
  }
}
