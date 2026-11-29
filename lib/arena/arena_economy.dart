import '../monsters/monster_models.dart';

/// Mine sizes from the plan (small, medium, large).
enum MineSize { small, medium, large }

extension MineSizeInfo on MineSize {
  String get nameAr => const {
        MineSize.small: 'صغير',
        MineSize.medium: 'متوسط',
        MineSize.large: 'كبير',
      }[this]!;

  /// Resources in each pile the mine drops.
  int get pileAmount => const [15, 25, 45][index];

  double get radius => const [2.5, 3.0, 5.0][index];
}

/// A neutral mine: captured by standing in it for [ArenaBalance.mineCaptureSeconds]
/// while no other player is inside; cannot be destroyed.
class ArenaMine {
  ArenaMine({
    required this.id,
    required this.x,
    required this.y,
    required this.size,
  });

  final String id;
  final double x;
  final double y;
  final MineSize size;
  String? ownerId;
  String? capturingOwnerId;
  double captureProgress = 0;
  double produceTimer = 0;

  double get radius => size.radius;
  double get captureFraction =>
      (captureProgress / ArenaBalance.mineCaptureSeconds).clamp(0.0, 1.0);
}

/// Produced resources that must be walked over to be collected.
class ResourcePile {
  ResourcePile({
    required this.id,
    required this.x,
    required this.y,
    required this.amount,
    required this.mineId,
  });

  final String id;
  final double x;
  final double y;
  final int amount;
  final String mineId;
  double age = 0;
}

/// A chest lying on the map; picked up by walking over it. Its contents
/// (equipment and weapons only) are opened after the match.
class MapChest {
  MapChest(this.id, this.x, this.y);
  final String id;
  final double x;
  final double y;
}

/// Lingering damage/control effects from abilities (plan: burn and poison
/// stack; freeze and stun temporarily disable the target).
enum StatusKind { burn, poison, freeze, stun }

class StatusEffect {
  StatusKind kind;
  double remaining;
  double damagePerSecond;
  String sourceOwnerId;

  StatusEffect({
    required this.kind,
    required this.remaining,
    required this.sourceOwnerId,
    this.damagePerSecond = 0,
  });

  bool get disables => kind == StatusKind.freeze || kind == StatusKind.stun;
}

/// Provisional match economy and combat values for the bots match.
/// Every number lives here so the owner can approve or replace them.
class ArenaBalance {
  const ArenaBalance._();

  // Resources
  static const int startingResources = 150;
  static const int baseCarryCapacity = 500;
  static const int carryUpgradeStep = 100;
  static int carryUpgradeCost(int upgradesSoFar) => 120 * (upgradesSoFar + 1);
  static const double deathResourceLoss = 0.20;
  static const int heroKillResources = 10;
  static int monsterKillResources(MonsterStats stats) =>
      (stats.purchaseCost ~/ 4).clamp(2, 60);

  // Mines
  static const int smallMineCount = 3; // 1 large + 4 medium + 3 small = 8
  static const double mineCaptureSeconds = 10;
  static const double mineProduceSeconds = 6;
  static const int maxPilesPerMine = 4;
  static const double pileLifetimeSeconds = 75;
  static const double pickupRadius = 1.6;

  // Random extras on the map
  static const double wildResourceSeconds = 25;
  static const int wildResourceAmount = 30;
  static const int maxWildPiles = 6;
  static const double chestSpawnSeconds = 90;
  static const int maxMapChests = 2;

  // Army
  static const int startingArmySize = 20;
  static const Map<MonsterType, int> defaultArmy = {
    MonsterType.blindStalker: 8,
    MonsterType.werewolf: 7,
    MonsterType.stoneGolem: 4,
    MonsterType.bogMonster: 1,
  };

  // Crystals
  static const int maxCrystals = 7;
  static int rebuildCost(int rebuildsSoFar) => 150 * (rebuildsSoFar + 1);
  static const double territoryRadius = 15;

  // Energy (values match config/match-combat.example.json)
  static const double maxEnergy = 100;
  static const double energyPerSecond = 8;
  static const List<double> ultimateEnergyCost = [30, 35, 40, 50];

  // Vision
  static const double visionRadius = 11;
}
