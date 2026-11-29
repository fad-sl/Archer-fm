import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color;

import '../heroes/hero_roster.dart';

/// Equipment slots from the plan: weapon, helmet, armor, boots, ring, necklace.
enum EquipmentSlot { weapon, helmet, armor, boots, ring, necklace }

extension EquipmentSlotText on EquipmentSlot {
  String get nameAr => const {
        EquipmentSlot.weapon: 'سلاح',
        EquipmentSlot.helmet: 'خوذة',
        EquipmentSlot.armor: 'درع',
        EquipmentSlot.boots: 'حذاء',
        EquipmentSlot.ring: 'خاتم',
        EquipmentSlot.necklace: 'قلادة',
      }[this]!;

  /// Each upgrade category has its own material (plan: currency alone is
  /// not enough).
  UpgradeMaterial get material => switch (this) {
        EquipmentSlot.weapon => UpgradeMaterial.weaponShard,
        EquipmentSlot.helmet ||
        EquipmentSlot.armor ||
        EquipmentSlot.boots =>
          UpgradeMaterial.armorShard,
        EquipmentSlot.ring ||
        EquipmentSlot.necklace =>
          UpgradeMaterial.jewelShard,
      };
}

/// Rarities from the plan, weakest first.
enum Rarity { common, rare, epic, legendary, mythic }

extension RarityInfo on Rarity {
  String get nameAr => const {
        Rarity.common: 'عادي',
        Rarity.rare: 'نادر',
        Rarity.epic: 'ملحمي',
        Rarity.legendary: 'أسطوري',
        Rarity.mythic: 'خرافي',
      }[this]!;

  Color get color => const {
        Rarity.common: Color(0xFF9AA5A0),
        Rarity.rare: Color(0xFF4DA3FF),
        Rarity.epic: Color(0xFFB36BFF),
        Rarity.legendary: Color(0xFFFFB347),
        Rarity.mythic: Color(0xFFFF4D6D),
      }[this]!;

  /// Provisional stat multiplier per rarity.
  double get statMultiplier => const [1.0, 1.35, 1.8, 2.4, 3.2][index];
}

enum UpgradeMaterial {
  weaponShard,
  armorShard,
  jewelShard,
  monsterEssence,
  leather,
  heroEmblem,
}

extension UpgradeMaterialText on UpgradeMaterial {
  String get nameAr => const {
        UpgradeMaterial.weaponShard: 'شظايا الأسلحة',
        UpgradeMaterial.armorShard: 'شظايا الدروع',
        UpgradeMaterial.jewelShard: 'شظايا المجوهرات',
        UpgradeMaterial.monsterEssence: 'جوهر الوحوش',
        UpgradeMaterial.leather: 'جلد الحقائب',
        UpgradeMaterial.heroEmblem: 'شارات الأبطال',
      }[this]!;
}

/// A kind of item. Weapon templates map 1:1 to the twelve hero weapons and
/// can only be equipped by their own hero.
class EquipmentTemplate {
  const EquipmentTemplate({
    required this.id,
    required this.slot,
    required this.nameAr,
    required this.baseHealth,
    required this.baseAttack,
    this.heroId,
  });

  final String id;
  final EquipmentSlot slot;
  final String nameAr;
  final int baseHealth;
  final int baseAttack;

  /// Set only for weapons.
  final HeroId? heroId;
}

/// Provisional balance values. Kept in one place so the owner can approve
/// or replace them without touching the rules.
class EquipmentBalance {
  const EquipmentBalance._();

  static const int maxLevel = 40;

  /// Per level each stat grows by this fraction of its base.
  static const double growthPerLevel = 0.06;

  static int upgradeCoinCost(Rarity rarity, int level) =>
      (20 * (rarity.index + 1) * math.pow(level, 1.25)).round();

  static int upgradeMaterialCost(Rarity rarity, int level) =>
      1 + (level ~/ 5) + rarity.index;

  static int sellPrice(Rarity rarity, int level) =>
      15 * (rarity.index + 1) * (rarity.index + 1) + 5 * (level - 1);

  /// Materials gained when a duplicate is converted.
  static int duplicateMaterials(Rarity rarity) =>
      const [2, 4, 8, 16, 32][rarity.index];
}

final List<EquipmentTemplate> equipmentCatalog = List.unmodifiable([
  for (final hero in archerFmHeroes)
    for (final weapon in hero.weapons)
      EquipmentTemplate(
        id: weapon.id,
        slot: EquipmentSlot.weapon,
        nameAr: weapon.nameAr,
        baseHealth: 0,
        baseAttack: (20 * weapon.damageMultiplier).round(),
        heroId: hero.id,
      ),
  const EquipmentTemplate(
      id: 'helm_leather',
      slot: EquipmentSlot.helmet,
      nameAr: 'خوذة جلدية',
      baseHealth: 40,
      baseAttack: 0),
  const EquipmentTemplate(
      id: 'helm_iron',
      slot: EquipmentSlot.helmet,
      nameAr: 'خوذة حديدية',
      baseHealth: 60,
      baseAttack: 0),
  const EquipmentTemplate(
      id: 'helm_crown',
      slot: EquipmentSlot.helmet,
      nameAr: 'تاج المحارب',
      baseHealth: 45,
      baseAttack: 4),
  const EquipmentTemplate(
      id: 'armor_cloth',
      slot: EquipmentSlot.armor,
      nameAr: 'رداء القماش',
      baseHealth: 70,
      baseAttack: 0),
  const EquipmentTemplate(
      id: 'armor_scale',
      slot: EquipmentSlot.armor,
      nameAr: 'درع الحراشف',
      baseHealth: 100,
      baseAttack: 0),
  const EquipmentTemplate(
      id: 'armor_plate',
      slot: EquipmentSlot.armor,
      nameAr: 'درع الصفائح',
      baseHealth: 130,
      baseAttack: -2),
  const EquipmentTemplate(
      id: 'boots_swift',
      slot: EquipmentSlot.boots,
      nameAr: 'حذاء الرحّالة',
      baseHealth: 30,
      baseAttack: 2),
  const EquipmentTemplate(
      id: 'boots_guard',
      slot: EquipmentSlot.boots,
      nameAr: 'حذاء الحارس',
      baseHealth: 50,
      baseAttack: 0),
  const EquipmentTemplate(
      id: 'boots_ember',
      slot: EquipmentSlot.boots,
      nameAr: 'حذاء الجمر',
      baseHealth: 35,
      baseAttack: 3),
  const EquipmentTemplate(
      id: 'ring_copper',
      slot: EquipmentSlot.ring,
      nameAr: 'خاتم نحاسي',
      baseHealth: 10,
      baseAttack: 5),
  const EquipmentTemplate(
      id: 'ring_sapphire',
      slot: EquipmentSlot.ring,
      nameAr: 'خاتم الياقوت الأزرق',
      baseHealth: 15,
      baseAttack: 7),
  const EquipmentTemplate(
      id: 'ring_shadow',
      slot: EquipmentSlot.ring,
      nameAr: 'خاتم الظل',
      baseHealth: 0,
      baseAttack: 10),
  const EquipmentTemplate(
      id: 'neck_amber',
      slot: EquipmentSlot.necklace,
      nameAr: 'قلادة الكهرمان',
      baseHealth: 25,
      baseAttack: 4),
  const EquipmentTemplate(
      id: 'neck_moon',
      slot: EquipmentSlot.necklace,
      nameAr: 'قلادة القمر',
      baseHealth: 35,
      baseAttack: 3),
  const EquipmentTemplate(
      id: 'neck_storm',
      slot: EquipmentSlot.necklace,
      nameAr: 'قلادة العاصفة',
      baseHealth: 15,
      baseAttack: 8),
]);

final Map<String, EquipmentTemplate> _templatesById = {
  for (final t in equipmentCatalog) t.id: t,
};

EquipmentTemplate templateById(String id) {
  final t = _templatesById[id];
  if (t == null) throw ArgumentError.value(id, 'id', 'unknown equipment');
  return t;
}

/// One owned item.
class EquipmentItem {
  EquipmentItem({
    required this.uid,
    required this.templateId,
    required this.rarity,
    this.level = 1,
  }) {
    templateById(templateId);
    if (level < 1 || level > EquipmentBalance.maxLevel) {
      throw ArgumentError.value(level, 'level');
    }
  }

  factory EquipmentItem.fromJson(Map<String, dynamic> json) => EquipmentItem(
        uid: json['uid'] as String,
        templateId: json['template'] as String,
        rarity: Rarity.values.byName(json['rarity'] as String),
        level: json['level'] as int,
      );

  final String uid;
  final String templateId;
  final Rarity rarity;
  int level;

  EquipmentTemplate get template => templateById(templateId);
  EquipmentSlot get slot => template.slot;
  bool get isMaxLevel => level >= EquipmentBalance.maxLevel;

  double get _scale =>
      rarity.statMultiplier *
      (1 + EquipmentBalance.growthPerLevel * (level - 1));

  int get health => (template.baseHealth * _scale).round();
  int get attack => (template.baseAttack * _scale).round();

  /// Single number used for account power.
  int get power => health + attack * 5;

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'template': templateId,
        'rarity': rarity.name,
        'level': level,
      };
}
