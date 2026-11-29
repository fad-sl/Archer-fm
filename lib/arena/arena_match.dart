import 'dart:math' as math;

import '../game/heroes/hero_roster.dart';
import '../monsters/monster_army.dart';
import '../monsters/monster_combat.dart';
import '../monsters/monster_combat_resolver.dart';
import '../monsters/monster_external_entity_adapter.dart';
import '../monsters/monster_match_combat_loop.dart';
import '../monsters/monster_match_runtime.dart';
import '../monsters/monster_models.dart';
import '../monsters/monster_navigation.dart';
import '../monsters/monster_projectile_manager.dart';
import '../monsters/monster_projectiles.dart';
import '../monsters/monster_ranged_attack_handler.dart';
import 'arena_economy.dart';
import 'arena_fog.dart';
import 'arena_map.dart';
import 'arena_navigation.dart';

/// One authoritative hero in the arena match.
///
/// Rendering (Hero3D) reads this state; combat, movement, health and respawn
/// stay independent of the widget layer so the match is unit-testable.
class ArenaHeroState {
  ArenaHeroState({
    required this.id,
    required this.ownerId,
    required this.playerIndex,
    required this.heroId,
    required this.x,
    required this.y,
    required this.spawnX,
    required this.spawnY,
  }) : health = 100;

  final String id;
  final String ownerId;
  final int playerIndex;

  /// Hero3D asset id: ranger, flame, shadow, storm.
  final String heroId;
  final double spawnX;
  final double spawnY;
  int get maxHealth => 100 + (level - 1) * 15 + gearHealth;

  /// Bonuses from equipped permanent gear (equal for bots: zero).
  int gearHealth = 0;
  int gearAttack = 0;

  /// Equipped weapon (plan: weapons differ in damage, range, attack speed
  /// and target count; all can attack while moving).
  String weaponId = '';
  String weaponNameAr = '';
  double weaponMultiplier = 1;
  double weaponRange = 4;
  double weaponCooldown = 0.6;
  int weaponTargets = 1;

  /// Fractional damage-over-time carried between ticks.
  double pendingDamage = 0;

  /// Ability energy (plan: abilities consume energy; basic attacks do not).
  double energy = 100;

  static const double respawnDelay = 10.0;

  /// Temporary protection after a respawn (plan: 5 seconds).
  static const double respawnProtectionSeconds = 5.0;
  double protectionRemaining = 0;
  bool get isProtected => protectionRemaining > 0;

  double x;
  double y;
  int health;
  double facingX = 0;
  double facingY = 1;
  double respawnRemaining = 0;
  int level = 1;
  int xp = 0;
  final List<double> ultCooldowns = [0, 0, 0, 0];
  int comboStep = 0;

  final List<(double, double)> path = [];
  int pathIndex = 0;

  bool get isAlive => health > 0;
  double get healthFraction => (health / maxHealth).clamp(0.0, 1.0).toDouble();

  bool applyDamage(double amount) {
    if (!amount.isFinite || amount < 0) {
      throw ArgumentError.value(amount, 'amount');
    }
    if (!isAlive || isProtected) return false;
    health = math.max(0, health - amount.round());
    if (!isAlive) respawnRemaining = respawnDelay;
    return !isAlive;
  }

  void respawn() {
    health = maxHealth;
    x = spawnX;
    y = spawnY;
    respawnRemaining = 0;
    protectionRemaining = respawnProtectionSeconds;
    path.clear();
    pathIndex = 0;
  }

  void clearPath() {
    path.clear();
    pathIndex = 0;
  }
}

class ArenaCampState {
  ArenaCampState({
    required this.camp,
    required this.ownerId,
    required this.army,
  }) : timer = camp.spawnSeconds;

  final ArenaCamp camp;
  final String ownerId;
  final MonsterArmy army;
  double timer;
  bool hasSpawned = false;

  int get aliveCount => army.aliveCount;
  bool get isWaiting => aliveCount == 0;
}

class ArenaControlPointState {
  ArenaControlPointState(this.point);

  final ArenaControlPoint point;
  String? ownerId;
  String? capturingOwnerId;
  double captureProgress = 0;

  static const double captureSeconds = 8;
}

class ArenaMatch {
  ArenaMatch({
    required this.map,
    MonsterCatalog? catalog,
    this.clock,
    this.matchDuration = const Duration(minutes: 10),
    String localHeroId = 'ranger',
    int localGearHealth = 0,
    int localGearAttack = 0,
    Map<MonsterType, int>? localArmy,
    int localCarryBonus = 0,
    Map<MonsterType, int> localMonsterLevels = const {},
    int localHeroLevel = 1,
    String? localWeaponId,
    math.Random? random,
  })  : catalog = catalog ?? defaultCatalog(),
        _random = random ?? math.Random() {
    final army = localArmy ?? ArenaBalance.defaultArmy;
    final armySize = army.values.fold<int>(0, (a, b) => a + b);
    if (armySize != ArenaBalance.startingArmySize ||
        army.values.any((c) => c < 0)) {
      throw ArgumentError.value(
          localArmy, 'localArmy', 'The free starting army is exactly 20.');
    }
    _localMonsterLevels = Map.of(localMonsterLevels);
    if (!_heroIds.contains(localHeroId)) {
      throw ArgumentError.value(localHeroId, 'localHeroId');
    }
    // The local player keeps the chosen hero; bots take the other heroes.
    final heroOrder = [
      localHeroId,
      ..._heroIds.where((id) => id != localHeroId),
    ];
    for (var i = 0; i < map.players.length; i++) {
      final player = map.players[i];
      scores[player.id] = 0;
      resources[player.id] = ArenaBalance.startingResources;
      carryCapacity[player.id] = ArenaBalance.baseCarryCapacity +
          (i == 0 ? math.max(0, localCarryBonus) : 0);
      heroes.add(ArenaHeroState(
        id: 'hero:${player.id}',
        ownerId: player.id,
        playerIndex: i,
        heroId: heroOrder[i % heroOrder.length],
        x: player.spawnX,
        y: player.spawnY,
        spawnX: player.spawnX,
        spawnY: player.spawnY,
      ));
    }

    // Bots play at the local player's level so the match stays fair.
    final level = localHeroLevel.clamp(1, maxLevel);
    for (final h in heroes) {
      _heroByOwner[h.ownerId] = h;
      h
        ..level = level
        ..health = h.maxHealth;
      equipWeapon(h, identical(h, heroes.first) ? localWeaponId : null);
    }
    localHero
      ..gearHealth = math.max(0, localGearHealth)
      ..gearAttack = math.max(0, localGearAttack)
      ..health = localHero.maxHealth;

    for (final camp in map.camps) {
      final ownerId = 'camp:${camp.id}';
      final army = MonsterArmy.fromUnits(
        ownerId: ownerId,
        idPrefix: ownerId,
        catalog: this.catalog,
        units: const [],
        castleX: camp.x,
        castleY: camp.y,
      );
      final state = ArenaCampState(camp: camp, ownerId: ownerId, army: army);
      camps.add(state);
      armies.add(army);
      _campByOwner[ownerId] = state;
      _externalEntities.add(MonsterExternalEntityAdapter(
        id: 'camp-anchor:${camp.id}',
        ownerId: ownerId,
        kind: MonsterTargetKind.crystal,
        isAlive: true,
        positionX: camp.x,
        positionY: camp.y,
        applyDamage: (_) => false,
      ));
    }

    for (final hero in heroes) {
      _externalEntities.add(MonsterExternalEntityAdapter(
        id: hero.id,
        ownerId: hero.ownerId,
        kind: MonsterTargetKind.hero,
        isAlive: hero.isAlive,
        positionX: hero.x,
        positionY: hero.y,
        isAliveNow: () => hero.isAlive,
        positionXNow: () => hero.x,
        positionYNow: () => hero.y,
        applyDamage: (amount) {
          final died = hero.applyDamage(amount);
          if (died) {
            hero.respawnRemaining = heroRespawnSeconds;
            _onHeroDeath(hero);
            addEvent(
                'سقط ${hero.ownerId}. إعادة الظهور بعد ${heroRespawnSeconds.toInt()} ث');
          }
          return died;
        },
      ));
    }

    for (final crystal in map.crystals) {
      _registerCrystal(crystal);
      _originalCrystalHealth
          .putIfAbsent(crystal.ownerId, () => [])
          .add(crystal.maxHealth);
    }
    for (final list in _originalCrystalHealth.values) {
      list.sort();
    }

    for (final point in map.controlPoints) {
      controlPoints.add(ArenaControlPointState(point));
      mines.add(ArenaMine(
        id: point.id,
        x: point.x,
        y: point.y,
        size: point.id == 'CentralAltar' ? MineSize.large : MineSize.medium,
      ));
    }
    // Plan: eight neutral mines. One large (centre), four medium (wells)
    // and three small ones placed randomly each match.
    for (var n = 0; n < ArenaBalance.smallMineCount; n++) {
      final spot = _randomOpenSpot();
      if (spot == null) continue;
      mines.add(ArenaMine(
          id: 'SmallMine${n + 1}',
          x: spot.$1,
          y: spot.$2,
          size: MineSize.small));
    }

    // Plan: each player starts with a free army of 20 beside the castle.
    for (var i = 0; i < map.players.length; i++) {
      final player = map.players[i];
      final playerArmy = MonsterArmy.fromUnits(
        ownerId: player.id,
        idPrefix: 'army:${player.id}',
        catalog: this.catalog,
        units: const [],
        castleX: player.castle.centerX,
        castleY: player.castle.centerY,
      );
      playerArmies[player.id] = playerArmy;
      armies.add(playerArmy);
      final composition = i == 0 ? army : ArenaBalance.defaultArmy;
      for (final entry in composition.entries) {
        for (var n = 0; n < entry.value; n++) {
          _spawnArmyUnit(player.id, entry.key);
        }
      }
    }

    final projectiles = MonsterProjectileManager(maxActiveProjectiles: 96);
    _grid = ArenaMonsterNavigationGrid(map);
    _gridRevision = map.revision;
    _combatLoop = MonsterMatchCombatLoop(
      combat: const MonsterCombatController(),
      resolver: const MonsterCombatResolver(),
      rangedHandler: const MonsterRangedAttackHandler(),
      projectiles: projectiles,
      projectileSpeed: 18,
      projectileId: (source) => '${source.id}-projectile-${_projectileSeq++}',
      navigationGrid: _grid,
      // Many armies chase moving targets: replan at most every ~10 ticks and
      // back off from unreachable goals instead of searching every frame.
      pathfinder: MonsterPathfinder(
        maxExpandedNodes: 4000,
        minCallsBetweenReplans: 10,
        failureBackoffCalls: 20,
      ),
      // Player armies engage enemies within reach and otherwise follow
      // their hero; neutral camps keep their own leash behaviour.
      targetFilter: (unit, target) =>
          !playerArmies.containsKey(unit.ownerId) ||
          _withinEngagement(unit, target),
      canActFor: (unit) => !_isDisabled(unit.id),
      // Plan: water slows monsters too.
      movementSpeedMultiplierFor: (unit) =>
          map.speedFactorAt(unit.positionX, unit.positionY),
    );
    _runtime = MonsterMatchRuntime(armies: armies, combatLoop: _combatLoop);
    // Players start beside their own castle, which is already explored.
    _updateFog(0, force: true);
  }

  static const List<String> _heroIds = ['ranger', 'flame', 'shadow', 'storm'];

  static const double heroMoveSpeed = 5.0;
  static const double heroAttackRange = 4.0;
  static const double heroDamage = 45.0;
  static const double heroRespawnSeconds = ArenaHeroState.respawnDelay;

  static const double towerDamage = 28.0;
  static const double towerCooldownSeconds = 1.2;

  final ArenaMap map;
  final MonsterCatalog catalog;
  final DateTime Function()? clock;

  final List<ArenaHeroState> heroes = [];
  final List<ArenaCampState> camps = [];
  final List<ArenaControlPointState> controlPoints = [];

  // ---- Plan economy: armies, resources, mines, rebuilding ----
  final Map<String, MonsterArmy> playerArmies = {};
  final Map<String, int> resources = {};
  final Map<String, int> carryCapacity = {};
  final Map<String, int> _carryUpgrades = {};
  final Map<String, int> _rebuilds = {};
  final Map<String, List<double>> _originalCrystalHealth = {};
  final List<ArenaMine> mines = [];
  final List<ResourcePile> piles = [];
  int _pileSeq = 0;
  int _spawnSeq = 0;
  Map<MonsterType, int> _localMonsterLevels = const {};

  int resourcesOf(String ownerId) => resources[ownerId] ?? 0;
  int capacityOf(String ownerId) =>
      carryCapacity[ownerId] ?? ArenaBalance.baseCarryCapacity;

  /// Adds resources up to the carry capacity; returns the amount kept.
  int addResources(String ownerId, int amount) {
    if (amount <= 0 || !resources.containsKey(ownerId)) return 0;
    final room = capacityOf(ownerId) - resourcesOf(ownerId);
    final kept = math.min(room, amount);
    if (kept > 0) resources[ownerId] = resourcesOf(ownerId) + kept;
    return math.max(0, kept);
  }

  bool _spend(String ownerId, int cost) {
    if (isOver || resourcesOf(ownerId) < cost) return false;
    resources[ownerId] = resourcesOf(ownerId) - cost;
    return true;
  }

  /// Permanent monster levels apply only to the local player's army.
  MonsterStats armyStats(String ownerId, MonsterType type) {
    final base = catalog[type].baseStats;
    final level = ownerId == localHero.ownerId
        ? (_localMonsterLevels[type] ?? 1).clamp(1, 40)
        : 1;
    if (level <= 1) return base;
    final g = 1 + 0.03 * (level - 1);
    final s = 1 + 0.01 * (level - 1);
    return MonsterStats(
      maxHealth: base.maxHealth * g,
      damage: base.damage * g,
      moveSpeed: base.moveSpeed * s,
      attackRange: base.attackRange,
      attackCooldown: base.attackCooldown,
      purchaseCost: base.purchaseCost,
    );
  }

  MonsterUnit _spawnArmyUnit(String ownerId, MonsterType type) {
    final player = map.players.firstWhere((p) => p.id == ownerId);
    final n = _spawnSeq++;
    final angle = n * 2.399963; // golden angle spreads units evenly
    final radius = 6.0 + (n % 5) * 0.9;
    final cell = map.nearestWalkable(map.worldToCell(
      player.castle.centerX + math.cos(angle) * radius,
      player.castle.centerY + math.sin(angle) * radius,
    ));
    final c = map.cellCenter(cell);
    final unit = playerArmies[ownerId]!.addUnit(type,
        positionX: c.$1, positionY: c.$2, stats: armyStats(ownerId, type));
    unit.order = MonsterOrder.auto;
    return unit;
  }

  int monsterPrice(MonsterType type) => catalog[type].baseStats.purchaseCost;

  /// Plan: all four types purchasable from the start; spawn beside the castle.
  bool buyMonster(String ownerId, MonsterType type) {
    if (!playerArmies.containsKey(ownerId)) return false;
    if (!_spend(ownerId, monsterPrice(type))) return false;
    _spawnArmyUnit(ownerId, type);
    return true;
  }

  int carryUpgradeCost(String ownerId) =>
      ArenaBalance.carryUpgradeCost(_carryUpgrades[ownerId] ?? 0);

  bool upgradeCarryCapacity(String ownerId) {
    if (!_spend(ownerId, carryUpgradeCost(ownerId))) return false;
    _carryUpgrades[ownerId] = (_carryUpgrades[ownerId] ?? 0) + 1;
    carryCapacity[ownerId] =
        capacityOf(ownerId) + ArenaBalance.carryUpgradeStep;
    return true;
  }

  int rebuildCost(String ownerId) =>
      ArenaBalance.rebuildCost(_rebuilds[ownerId] ?? 0);

  bool canRebuild(String ownerId) =>
      aliveCrystalsCount(ownerId) < ArenaBalance.maxCrystals &&
      resourcesOf(ownerId) >= rebuildCost(ownerId);

  bool _clearOfMines(double x, double y) => mines.every((m) =>
      (m.x - x) * (m.x - x) + (m.y - y) * (m.y - y) >
      (m.radius + 1.5) * (m.radius + 1.5));

  /// Plan: rebuild anywhere in own territory if clear of obstacles and mines;
  /// immediate after payment, allowed during combat. With no position the
  /// first free spot (original crystal sites first) is used.
  ArenaCrystal? rebuildCrystal(String ownerId, {double? x, double? y}) {
    if (!canRebuild(ownerId)) return null;
    final player = map.players.firstWhere((p) => p.id == ownerId);
    final candidates = <(double, double)>[
      if (x != null && y != null) (x, y),
      if (x == null)
        for (final c in map.crystalsOf(ownerId).where((c) => !c.isAlive))
          (c.x, c.y),
      if (x == null)
        for (var r = 6.0; r <= ArenaBalance.territoryRadius; r += 2)
          for (var a = 0; a < 16; a++)
            (
              player.castle.centerX + math.cos(a * math.pi / 8) * r,
              player.castle.centerY + math.sin(a * math.pi / 8) * r
            ),
    ];
    for (final (cx, cy) in candidates) {
      final dx = cx - player.castle.centerX, dy = cy - player.castle.centerY;
      if (dx * dx + dy * dy >
          ArenaBalance.territoryRadius * ArenaBalance.territoryRadius) {
        continue;
      }
      if (!_clearOfMines(cx, cy)) continue;
      final rx = cx.roundToDouble(), ry = cy.roundToDouble();
      final rect = ArenaRect(rx - 1, ry - 1, rx + 1, ry + 1);
      if (!map.canPlace(rect)) continue;
      final n = _rebuilds[ownerId] ?? 0;
      final hpList = _originalCrystalHealth[ownerId] ?? const [1500.0];
      final crystal = ArenaCrystal(
        id: '$ownerId-R${n + 1}',
        ownerId: ownerId,
        tier: 'rebuilt',
        x: rx,
        y: ry,
        footprint: rect,
        maxHealth: hpList[n % hpList.length],
      );
      if (!map.addCrystal(crystal)) continue;
      _spend(ownerId, rebuildCost(ownerId));
      _rebuilds[ownerId] = n + 1;
      _registerCrystal(crystal);
      _fallenCastles.remove(ownerId);
      addEvent('أعاد $ownerId بناء بلورة');
      return crystal;
    }
    return null;
  }

  /// Army units engage targets near themselves or near their own hero.
  static const double engagementRadius = 14;

  bool _withinEngagement(MonsterUnit unit, MonsterTarget target) {
    // Camp anchors only mark neutral camps; they cannot be damaged.
    if (target.id.startsWith('camp-anchor:')) return false;
    double d2(double ax, double ay) =>
        (ax - target.x) * (ax - target.x) + (ay - target.y) * (ay - target.y);
    const r2 = engagementRadius * engagementRadius;
    if (d2(unit.positionX, unit.positionY) <= r2) return true;
    final hero = _heroByOwner[unit.ownerId];
    if (hero != null && hero.isAlive && d2(hero.x, hero.y) <= r2) return true;
    // Plan: monsters automatically defend their owner's crystals.
    if (target.kind == MonsterTargetKind.crystal) return false;
    const defend2 = defenseRadius * defenseRadius;
    for (final c in map.crystalsOf(unit.ownerId)) {
      if (c.isAlive && d2(c.x, c.y) <= defend2) return true;
    }
    return false;
  }

  /// Enemies this close to an own crystal pull the army back to defend.
  static const double defenseRadius = 8;

  final Map<String, ArenaHeroState> _heroByOwner = {};

  /// Idle army units walk with their hero (plan: groups move together).
  void _armiesFollowHeroes(double seconds) {
    for (final entry in playerArmies.entries) {
      final hero = _heroByOwner[entry.key];
      if (hero == null || !hero.isAlive) continue;
      var i = 0;
      for (final unit in entry.value.units) {
        i++;
        if (!unit.isAlive || unit.targetId != null || _isDisabled(unit.id)) {
          continue;
        }
        final angle = i * 2.399963;
        final ring = 2.5 + (i % 4) * 0.8;
        final tx = hero.x + math.cos(angle) * ring;
        final ty = hero.y + math.sin(angle) * ring;
        final dx = tx - unit.positionX, dy = ty - unit.positionY;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 0.6) continue;
        final step = math.min(
            dist,
            unit.stats.moveSpeed *
                seconds *
                map.speedFactorAt(unit.positionX, unit.positionY));
        final nx = unit.positionX + dx / dist * step;
        final ny = unit.positionY + dy / dist * step;
        if (map.walkableAt(nx, ny)) {
          unit.positionX = nx;
          unit.positionY = ny;
        } else if (map.walkableAt(nx, unit.positionY)) {
          unit.positionX = nx;
        } else if (map.walkableAt(unit.positionX, ny)) {
          unit.positionY = ny;
        }
      }
    }
  }

  // ---- Random extra resources and chests (plan) ----
  final math.Random _random;
  final List<MapChest> mapChests = [];
  final Map<String, int> chestsCollected = {};
  double _wildTimer = 20;
  double _chestTimer = 60;
  int _chestSeq = 0;

  (double, double)? _randomOpenSpot() {
    for (var attempt = 0; attempt < 30; attempt++) {
      final x = (_random.nextDouble() * 2 - 1) * 40;
      final y = (_random.nextDouble() * 2 - 1) * 40;
      if (!map.walkableAt(x, y) ||
          map.isWaterAt(x, y) ||
          !_clearOfMines(x, y)) {
        continue;
      }
      final tooCloseToCastle = map.players.any((p) {
        final dx = p.castle.centerX - x, dy = p.castle.centerY - y;
        return dx * dx + dy * dy < 12 * 12;
      });
      if (!tooCloseToCastle) return (x, y);
    }
    return null;
  }

  void _updateWildSpawns(double seconds) {
    _wildTimer -= seconds;
    if (_wildTimer <= 0) {
      _wildTimer = ArenaBalance.wildResourceSeconds;
      final spot = _randomOpenSpot();
      if (spot != null &&
          piles.where((p) => p.mineId == 'wild').length <
              ArenaBalance.maxWildPiles) {
        piles.add(ResourcePile(
            id: 'pile${_pileSeq++}',
            x: spot.$1,
            y: spot.$2,
            amount: ArenaBalance.wildResourceAmount,
            mineId: 'wild'));
      }
    }
    _chestTimer -= seconds;
    if (_chestTimer <= 0) {
      _chestTimer = ArenaBalance.chestSpawnSeconds;
      final spot = _randomOpenSpot();
      if (spot != null && mapChests.length < ArenaBalance.maxMapChests) {
        mapChests.add(MapChest('chest${_chestSeq++}', spot.$1, spot.$2));
        addEvent('ظهر صندوق على الخريطة!');
      }
    }
    for (final hero in heroes) {
      if (!hero.isAlive) continue;
      mapChests.removeWhere((c) {
        final dx = c.x - hero.x, dy = c.y - hero.y;
        if (dx * dx + dy * dy >
            ArenaBalance.pickupRadius * ArenaBalance.pickupRadius) {
          return false;
        }
        chestsCollected[hero.ownerId] =
            (chestsCollected[hero.ownerId] ?? 0) + 1;
        addEvent('${hero.ownerId} التقط صندوقاً');
        return true;
      });
    }
  }

  // ---- Fog of war and vision for the local player ----
  final ArenaFog fog = ArenaFog();
  double _fogTimer = 0;

  /// Points that currently see around them: hero, army and crystals.
  Iterable<(double, double)> _visionSources(String ownerId) sync* {
    final hero = _heroByOwner[ownerId];
    if (hero != null && hero.isAlive) yield (hero.x, hero.y);
    for (final u in playerArmies[ownerId]?.units ?? const <MonsterUnit>[]) {
      if (u.isAlive) yield (u.positionX, u.positionY);
    }
    for (final c in map.crystalsOf(ownerId)) {
      if (c.isAlive) yield (c.x, c.y);
    }
  }

  void _updateFog(double seconds, {bool force = false}) {
    _fogTimer -= seconds;
    if (!force && _fogTimer > 0) return;
    _fogTimer = 0.25;
    for (final (x, y) in _visionSources(localHero.ownerId)) {
      fog.reveal(x, y, ArenaBalance.visionRadius);
    }
  }

  /// Plan: enemy monsters (and heroes) are shown only when nearby.
  bool visibleToLocal(double x, double y) {
    const r2 = ArenaBalance.visionRadius * ArenaBalance.visionRadius;
    for (final (sx, sy) in _visionSources(localHero.ownerId)) {
      final dx = sx - x, dy = sy - y;
      if (dx * dx + dy * dy <= r2) return true;
    }
    return false;
  }

  // ---- Status effects (burn/poison stack; freeze/stun disable) ----
  final Map<String, List<StatusEffect>> statusEffects = {};

  bool _isDisabled(String id) =>
      statusEffects[id]?.any((e) => e.disables && e.remaining > 0) ?? false;

  bool isHeroDisabled(ArenaHeroState hero) => _isDisabled(hero.id);

  void _updateStatusEffects(double seconds) {
    if (statusEffects.isEmpty) return;
    final units = {for (final u in _runtime.liveUnits) u.id: u};
    final heroesById = {for (final h in heroes) h.id: h};
    statusEffects.removeWhere((id, effects) {
      final unit = units[id];
      final hero = heroesById[id];
      if ((unit == null || !unit.isAlive) && (hero == null || !hero.isAlive)) {
        return true;
      }
      for (final e in effects) {
        final dt = math.min(seconds, e.remaining);
        e.remaining -= seconds;
        if (e.damagePerSecond <= 0 || dt <= 0) continue;
        final dmg = e.damagePerSecond * dt;
        if (unit != null && unit.isAlive) {
          if (unit.applyDamage(dmg)) {
            final killer = _heroByOwner[e.sourceOwnerId];
            if (killer != null) {
              grantXp(killer, _xpForMonster(unit));
              _addScore(killer.ownerId, scoreMonsterKill);
              addResources(killer.ownerId,
                  ArenaBalance.monsterKillResources(unit.stats));
            }
          }
        } else if (hero != null && hero.isAlive) {
          hero.pendingDamage += dmg;
          if (hero.pendingDamage >= 1) {
            final whole = hero.pendingDamage.floorToDouble();
            hero.pendingDamage -= whole;
            if (hero.applyDamage(whole)) {
              _onHeroDeath(hero, killerOwnerId: e.sourceOwnerId);
              _addScore(e.sourceOwnerId, scoreHeroKill);
            }
          }
        }
      }
      // Disabled monsters cannot attack while frozen/stunned.
      if (unit != null && effects.any((e) => e.disables && e.remaining > 0)) {
        unit.lastAttackAt = _now;
      }
      effects.removeWhere((e) => e.remaining <= 0);
      return effects.isEmpty;
    });
  }

  void applyStatus(String targetId, StatusEffect effect) {
    statusEffects.putIfAbsent(targetId, () => []).add(effect);
  }

  void _registerCrystal(ArenaCrystal crystal) {
    _externalEntities.add(MonsterExternalEntityAdapter(
      id: 'crystal:${crystal.id}',
      ownerId: crystal.ownerId,
      kind: MonsterTargetKind.crystal,
      isAlive: crystal.isAlive,
      positionX: crystal.x,
      positionY: crystal.y,
      isAliveNow: () => crystal.isAlive,
      applyDamage: (amount) {
        final destroyed = crystal.applyDamage(amount);
        if (destroyed) _onCrystalDestroyed(crystal);
        return destroyed;
      },
    ));
  }

  /// Plan: a dead hero loses 20% of current match resources.
  void _onHeroDeath(ArenaHeroState hero, {String? killerOwnerId}) {
    final lost =
        (resourcesOf(hero.ownerId) * ArenaBalance.deathResourceLoss).floor();
    resources[hero.ownerId] = resourcesOf(hero.ownerId) - lost;
    if (killerOwnerId != null) {
      addResources(killerOwnerId, ArenaBalance.heroKillResources);
    }
  }

  void _updateMines(double seconds) {
    for (final mine in mines) {
      final inside = <String>{};
      for (final hero in heroes) {
        if (!hero.isAlive) continue;
        final dx = hero.x - mine.x, dy = hero.y - mine.y;
        if (dx * dx + dy * dy <= mine.radius * mine.radius) {
          inside.add(hero.ownerId);
        }
      }
      // Contested: progress pauses until only one player remains.
      if (inside.length == 1) {
        final owner = inside.single;
        if (mine.ownerId != owner) {
          if (mine.capturingOwnerId != owner) {
            mine.capturingOwnerId = owner;
            mine.captureProgress = 0;
          }
          mine.captureProgress += seconds;
          if (mine.captureProgress >= ArenaBalance.mineCaptureSeconds) {
            mine.ownerId = owner;
            mine.capturingOwnerId = null;
            mine.captureProgress = 0;
            mine.produceTimer = 0;
            addEvent('سيطر $owner على منجم ${mine.size.nameAr}');
          }
        }
      } else if (inside.isEmpty && mine.capturingOwnerId != null) {
        mine.capturingOwnerId = null;
        mine.captureProgress = 0;
      }
      // Owned mines keep producing while the owner is elsewhere.
      if (mine.ownerId == null) continue;
      mine.produceTimer += seconds;
      if (mine.produceTimer < ArenaBalance.mineProduceSeconds) continue;
      mine.produceTimer = 0;
      if (piles.where((p) => p.mineId == mine.id).length >=
          ArenaBalance.maxPilesPerMine) {
        continue;
      }
      final a = (_pileSeq * 2.1) % (math.pi * 2);
      final r = mine.radius * 0.6;
      piles.add(ResourcePile(
        id: 'pile${_pileSeq++}',
        x: mine.x + math.cos(a) * r,
        y: mine.y + math.sin(a) * r,
        amount: mine.size.pileAmount,
        mineId: mine.id,
      ));
    }
  }

  /// Piles must be physically collected by walking over them.
  void _updatePiles(double seconds) {
    piles.removeWhere((p) {
      p.age += seconds;
      return p.age >= ArenaBalance.pileLifetimeSeconds;
    });
    for (final hero in heroes) {
      if (!hero.isAlive) continue;
      piles.removeWhere((p) {
        final dx = p.x - hero.x, dy = p.y - hero.y;
        if (dx * dx + dy * dy >
            ArenaBalance.pickupRadius * ArenaBalance.pickupRadius) {
          return false;
        }
        // Full carriers leave the pile on the ground.
        return addResources(hero.ownerId, p.amount) > 0;
      });
    }
  }

  final List<MonsterArmy> armies = [];
  final List<MonsterExternalEntityAdapter> _externalEntities = [];
  final Map<String, ArenaCampState> _campByOwner = {};
  final Map<String, ArenaCampState> _campByUnit = {};
  final Map<String, double> _towerCooldowns = {};
  final List<String> _events = [];

  late final MonsterMatchCombatLoop _combatLoop;
  late MonsterMatchRuntime _runtime;
  late ArenaMonsterNavigationGrid _grid;
  int _gridRevision = 0;
  int _projectileSeq = 0;
  DateTime _now = DateTime.utc(2026, 11, 26, 12);
  bool _disposed = false;

  MonsterMatchRuntime get runtime => _runtime;
  ArenaMonsterNavigationGrid get navigationGrid => _grid;
  List<MonsterUnit> get liveMonsters => _runtime.liveUnits;
  List<MonsterUnit> get dyingMonsters => _runtime.dyingUnits;
  List<MonsterProjectile> get projectiles => _combatLoop.projectiles.active;
  Set<String> get attackingMonsterIds =>
      _runtime.lastResult?.attackingUnitIds ?? const {};

  List<String> get events => List.unmodifiable(_events);
  List<ArenaCrystal> get crystals => map.crystals;

  ArenaHeroState get localHero => heroes.first;
  ArenaPlayer get localPlayer => map.players.first;

  String get clockLabel {
    final minutes = _now.minute.toString().padLeft(2, '0');
    final seconds = _now.second.toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  static MonsterCatalog defaultCatalog() => MonsterCatalog({
        MonsterType.blindStalker: MonsterDefinition(
          type: MonsterType.blindStalker,
          baseStats: MonsterStats(
            // goblin camp: 150 HP / 12 damage / 10 gold (design table).
            maxHealth: 150,
            damage: 12,
            moveSpeed: 3.5,
            attackRange: 2.2,
            attackCooldown: const Duration(milliseconds: 900),
            purchaseCost: 10,
          ),
        ),
        MonsterType.werewolf: MonsterDefinition(
          type: MonsterType.werewolf,
          baseStats: MonsterStats(
            // wolf camp: 400 HP / 30 damage / 30 gold.
            maxHealth: 400,
            damage: 30,
            moveSpeed: 5.5,
            attackRange: 2.4,
            attackCooldown: const Duration(milliseconds: 800),
            purchaseCost: 30,
          ),
        ),
        MonsterType.stoneGolem: MonsterDefinition(
          type: MonsterType.stoneGolem,
          baseStats: MonsterStats(
            // golem camp: 1400 HP / 70 damage / 100 gold.
            maxHealth: 1400,
            damage: 70,
            moveSpeed: 2.0,
            attackRange: 3.0,
            attackCooldown: const Duration(milliseconds: 1400),
            purchaseCost: 100,
          ),
        ),
        MonsterType.bogMonster: MonsterDefinition(
          type: MonsterType.bogMonster,
          baseStats: MonsterStats(
            // crystal drake: 6000 HP / 140 damage / 500 gold.
            maxHealth: 6000,
            damage: 140,
            moveSpeed: 3.0,
            attackRange: 3.5,
            attackCooldown: const Duration(milliseconds: 1500),
            purchaseCost: 500,
          ),
        ),
      });

  /// Closest available 3D monster for each authored camp type.
  ///
  /// The package has four camp types (goblin/wolf/golem/crystal_drake) but the
  /// integrated 3D pack has four different monsters. The mapping keeps the
  /// authored counts, HP, damage and gold while documenting the visual
  /// conflict instead of silently renaming the map data.
  static MonsterType monsterTypeForCamp(ArenaCampType type) {
    switch (type) {
      case ArenaCampType.goblin:
        return MonsterType.blindStalker;
      case ArenaCampType.wolf:
        return MonsterType.werewolf;
      case ArenaCampType.golem:
        return MonsterType.stoneGolem;
      case ArenaCampType.crystalDrake:
        return MonsterType.bogMonster;
    }
  }

  static String campLabel(ArenaCampType type) {
    switch (type) {
      case ArenaCampType.goblin:
        return 'عفريت';
      case ArenaCampType.wolf:
        return 'ذئب';
      case ArenaCampType.golem:
        return 'غولم';
      case ArenaCampType.crystalDrake:
        return 'تنين البلورة';
    }
  }

  ArenaCampState? campForUnit(String unitId) => _campByUnit[unitId];

  Iterable<ArenaCrystal> aliveCrystalsOf(String ownerId) =>
      map.crystals.where((c) => c.ownerId == ownerId && c.isAlive);

  int aliveCrystalsCount(String ownerId) => aliveCrystalsOf(ownerId).length;

  ArenaHeroState heroFor(String ownerId) =>
      heroes.firstWhere((hero) => hero.ownerId == ownerId);

  void _onCrystalDestroyed(ArenaCrystal crystal) {
    map.destroyCrystal(crystal.id);
    addEvent('تحطمت بلورة ${crystal.id} (${crystal.ownerId}) وفُتح ممرها');
  }

  void _syncDestroyedCrystals() {
    for (final crystal in map.crystals) {
      if (crystal.destroyed) map.destroyCrystal(crystal.id);
    }
  }

  String? winnerId;

  /// Kept for the bots AI and older callers. Under the plan's rules a player
  /// is never removed from the match: losing every crystal only drops the
  /// castle, and the hero keeps fighting.
  final Set<String> eliminated = {};
  bool isEliminated(String ownerId) => eliminated.contains(ownerId);

  /// Plan rule: match lengths of 10, 20, 30, 45 or 60 minutes.
  static const List<int> allowedDurationsMinutes = [10, 20, 30, 45, 60];
  final Duration matchDuration;
  Duration elapsedMatch = Duration.zero;
  Duration get remainingTime {
    final left = matchDuration - elapsedMatch;
    return left.isNegative ? Duration.zero : left;
  }

  bool get isOver => winnerId != null;

  /// Provisional score values until the owner approves the final table.
  static const int scoreCrystal = 100;
  static const int scoreHeroKill = 50;
  static const int scoreMonsterKill = 10;
  final Map<String, int> scores = {};
  int scoreOf(String ownerId) => scores[ownerId] ?? 0;
  void _addScore(String ownerId, int points) {
    if (isOver || !scores.containsKey(ownerId)) return;
    scores[ownerId] = scoreOf(ownerId) + points;
  }

  /// Players sorted by final ranking: score, then alive crystals.
  List<String> get standings {
    final ids = map.players.map((p) => p.id).toList();
    ids.sort((a, b) {
      final byScore = scoreOf(b).compareTo(scoreOf(a));
      if (byScore != 0) return byScore;
      return aliveCrystalsCount(b).compareTo(aliveCrystalsCount(a));
    });
    return ids;
  }

  /// The castle cannot be attacked directly: its crystals must fall first,
  /// and the castle falls together with the last crystal.
  bool isCastleDestroyed(String ownerId) => aliveCrystalsCount(ownerId) == 0;

  bool isCastleVulnerable(String ownerId) => false;

  double _distToRect(ArenaRect r, double x, double y) {
    final dx = math.max(math.max(r.left - x, 0.0), x - r.right);
    final dy = math.max(math.max(r.bottom - y, 0.0), y - r.top);
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Castles take no direct damage under the plan's rules.
  bool damageCastle(ArenaHeroState attacker, String ownerId, double dmg) =>
      false;

  (double, double)? nearestEnemyObjective(ArenaHeroState hero) {
    (double, double)? best;
    var bestD = double.infinity;
    for (final c in map.crystals) {
      if (!c.isAlive || c.ownerId == hero.ownerId) continue;
      final dx = c.x - hero.x, dy = c.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestD) {
        bestD = d2;
        best = (c.x, c.y);
      }
    }
    return best;
  }

  final Set<String> _fallenCastles = {};

  void _checkWinner() {
    if (winnerId != null) return;
    for (final player in map.players) {
      if (_fallenCastles.contains(player.id)) continue;
      if (!isCastleDestroyed(player.id)) continue;
      _fallenCastles.add(player.id);
      addEvent('سقطت قلعة ${player.id}');
    }
    final holders = map.players
        .where((p) => aliveCrystalsCount(p.id) > 0)
        .map((p) => p.id)
        .toList();
    if (holders.length == 1) {
      _finish(holders.first, 'آخر لاعب يملك بلورات');
      return;
    }
    if (elapsedMatch >= matchDuration || holders.isEmpty) {
      _finish(standings.first, 'انتهى الوقت');
    }
  }

  void _finish(String winner, String reason) {
    winnerId = winner;
    addEvent('فاز $winner ($reason)');
  }

  void addEvent(String message) {
    _events.insert(0, message);
    if (_events.length > 12) _events.removeRange(12, _events.length);
  }

  /// Advances the authoritative arena simulation.
  void update(Duration elapsed) {
    if (_disposed) throw StateError('ArenaMatch was disposed.');
    if (elapsed.isNegative) throw ArgumentError.value(elapsed, 'elapsed');
    if (elapsed == Duration.zero || isOver) return;
    final seconds = elapsed.inMicroseconds / 1e6;
    _now = _now.add(elapsed);
    elapsedMatch += elapsed;
    for (final h in heroes) {
      if (h.isAlive) {
        h.energy = math.min(ArenaBalance.maxEnergy,
            h.energy + ArenaBalance.energyPerSecond * seconds);
      }
      if (h.protectionRemaining > 0) {
        h.protectionRemaining = math.max(0, h.protectionRemaining - seconds);
      }
    }

    _syncDestroyedCrystals();
    _updateHeroRespawns(seconds);
    for (final h in heroes) {
      for (var i = 0; i < h.ultCooldowns.length; i++) {
        if (h.ultCooldowns[i] > 0) {
          h.ultCooldowns[i] = math.max(0, h.ultCooldowns[i] - seconds);
        }
      }
    }
    _updateCampSpawns(seconds);
    _updateHeroPaths(seconds);
    _updateTowers(seconds);
    _updateMines(seconds);
    _updateWildSpawns(seconds);
    _updatePiles(seconds);
    _updateStatusEffects(seconds);
    _updateFog(seconds);
    _tickMonsters(elapsed);
    _armiesFollowHeroes(seconds);
    _enforceLeash(seconds);
    _checkWinner();
  }

  void _updateHeroRespawns(double seconds) {
    for (final hero in heroes) {
      if (hero.isAlive) continue;
      hero.respawnRemaining -= seconds;
      if (hero.respawnRemaining <= 0) {
        hero.respawn();
        addEvent('عاد ${hero.ownerId} إلى نقطة البداية');
      }
    }
  }

  void _updateCampSpawns(double seconds) {
    for (final state in camps) {
      if (state.aliveCount > 0) continue;
      state.timer -= seconds;
      if (state.timer > 0) continue;
      _spawnCamp(state);
    }
  }

  void _spawnCamp(ArenaCampState state) {
    final camp = state.camp;
    final type = monsterTypeForCamp(camp.type);
    final centerCell = map.nearestWalkable(map.worldToCell(camp.x, camp.y));
    for (var i = 0; i < camp.count; i++) {
      final angle = camp.count == 1 ? 0.0 : i / camp.count * math.pi * 2;
      final radius = camp.count == 1 ? 0.0 : 1.2;
      var x = camp.x + math.cos(angle) * radius;
      var y = camp.y + math.sin(angle) * radius;
      if (!map.walkableAt(x, y)) {
        final cell = map.nearestWalkable(map.worldToCell(x, y));
        final center = map.cellCenter(cell);
        x = center.$1;
        y = center.$2;
      }
      if (!map.walkableAt(x, y)) {
        final center = map.cellCenter(centerCell);
        x = center.$1;
        y = center.$2;
      }
      final unit = state.army.addUnit(type, positionX: x, positionY: y);
      _campByUnit[unit.id] = state;
    }
    state.timer = camp.respawnSeconds;
    state.hasSpawned = true;
    addEvent('ظهر ${camp.count} × ${campLabel(camp.type)} في ${camp.id}');
  }

  void _updateHeroPaths(double seconds) {
    for (final hero in heroes) {
      if (!hero.isAlive || _isDisabled(hero.id)) continue;
      final distance =
          heroMoveSpeed * seconds * map.speedFactorAt(hero.x, hero.y);
      if (hero.path.isNotEmpty) {
        _advanceAlongPath(hero, distance);
      }
    }
  }

  void _advanceAlongPath(ArenaHeroState hero, double distance) {
    var remaining = distance;
    while (remaining > 0 && hero.pathIndex < hero.path.length) {
      final target = hero.path[hero.pathIndex];
      final dx = target.$1 - hero.x;
      final dy = target.$2 - hero.y;
      final segment = math.sqrt(dx * dx + dy * dy);
      if (segment <= 0.08) {
        hero.pathIndex++;
        continue;
      }
      final step = math.min(remaining, segment);
      final nx = hero.x + dx / segment * step;
      final ny = hero.y + dy / segment * step;
      if (!map.walkableAt(nx, ny)) {
        hero.clearPath();
        return;
      }
      hero.x = nx;
      hero.y = ny;
      hero.facingX = dx / segment;
      hero.facingY = dy / segment;
      remaining -= step;
      if (step >= segment - 1e-9) hero.pathIndex++;
    }
    if (hero.pathIndex >= hero.path.length) hero.clearPath();
  }

  /// Tap-to-move: computes a weighted A* route and stores it for [update].
  List<ArenaCell> moveHeroTo(ArenaHeroState hero, double x, double y) {
    if (!hero.isAlive) return const [];
    final start = map.worldToCell(hero.x, hero.y);
    final requested = map.worldToCell(x, y);
    final goal = map.nearestWalkable(requested);
    if (start == goal) return const [];
    final cells = map.findPath(start, goal);
    if (cells.isEmpty) {
      addEvent('لا يوجد مسار إلى الهدف');
      return const [];
    }
    final waypoints = map.worldPath(cells);
    hero.path
      ..clear()
      ..add((hero.x, hero.y))
      ..addAll(waypoints);
    hero.pathIndex = 0;
    return cells;
  }

  /// Joystick/direct movement with cell collision and axis sliding.
  bool moveHeroBy(ArenaHeroState hero, double dx, double dy, Duration elapsed) {
    if (!hero.isAlive || elapsed.isNegative || _isDisabled(hero.id)) {
      return false;
    }
    final length = math.sqrt(dx * dx + dy * dy);
    if (!length.isFinite || length < 0.001) return false;
    final seconds = elapsed.inMicroseconds / 1e6;
    final step = heroMoveSpeed * seconds * map.speedFactorAt(hero.x, hero.y);
    final ux = dx / length;
    final uy = dy / length;
    hero.clearPath();
    hero.facingX = ux;
    hero.facingY = uy;

    var nx = hero.x + ux * step;
    var ny = hero.y + uy * step;
    if (map.walkableAt(nx, ny)) {
      hero.x = nx;
      hero.y = ny;
      return true;
    }
    nx = hero.x + ux * step;
    if (map.walkableAt(nx, hero.y)) {
      hero.x = nx;
      return true;
    }
    ny = hero.y + uy * step;
    if (map.walkableAt(hero.x, ny)) {
      hero.y = ny;
      return true;
    }
    return false;
  }

  void _updateTowers(double seconds) {
    for (final tower in map.towers) {
      var cooldown = (_towerCooldowns[tower.id] ?? 0) - seconds;
      if (cooldown > 0) {
        _towerCooldowns[tower.id] = cooldown;
        continue;
      }
      MonsterUnit? best;
      var bestDistance = double.infinity;
      for (final unit in _runtime.liveUnits) {
        if (!unit.isAlive || unit.ownerId == tower.ownerId) continue;
        final dx = unit.positionX - tower.rect.centerX;
        final dy = unit.positionY - tower.rect.centerY;
        final d2 = dx * dx + dy * dy;
        if (d2 > tower.range * tower.range || d2 >= bestDistance) continue;
        if (!map.lineOfSight(
          tower.rect.centerX,
          tower.rect.centerY,
          unit.positionX,
          unit.positionY,
        )) {
          continue;
        }
        best = unit;
        bestDistance = d2;
      }
      if (best == null) continue;
      best.applyDamage(towerDamage);
      _towerCooldowns[tower.id] = towerCooldownSeconds;
      addEvent('برج ${tower.id} أصاب ${campLabelForUnit(best)}');
    }
  }

  String campLabelForUnit(MonsterUnit unit) {
    final camp = _campByUnit[unit.id];
    if (camp == null) return 'وحش';
    return campLabel(camp.camp.type);
  }

  void _tickMonsters(Duration elapsed) {
    if (map.revision != _gridRevision) {
      _grid = ArenaMonsterNavigationGrid(map);
      _gridRevision = map.revision;
    }
    if (_runtime.liveUnits.isEmpty) return;
    _runtime.tick(
      externalEntities: _externalEntities,
      now: _now,
      elapsed: elapsed,
      navigationGrid: _grid,
    );
  }

  void _enforceLeash(double seconds) {
    for (final state in camps) {
      for (final unit in state.army.units) {
        if (!unit.isAlive) continue;
        final dx = unit.positionX - state.camp.x;
        final dy = unit.positionY - state.camp.y;
        final distance = math.sqrt(dx * dx + dy * dy);
        if (distance > state.camp.leash) {
          unit.targetId = null;
          unit.targetKind = null;
        } else if (distance <= state.camp.leash * 0.5 &&
            unit.targetId == null &&
            unit.health < unit.stats.maxHealth) {
          unit.health = math.min(
            unit.stats.maxHealth,
            unit.health + unit.stats.maxHealth * 0.08 * seconds,
          );
        }
      }
    }
  }

  static const List<double> comboDamage = [30, 40, 50, 65, 100];
  static const int maxLevel = 40;
  static const List<int> ultUnlockLevels = [1, 10, 20, 30];
  static const List<double> ultCooldownSeconds = [10, 18, 26, 40];
  static const List<double> ultDamage = [60, 100, 140, 200];
  static const List<double> ultRadius = [4, 5, 6, 7];

  /// Cumulative XP required to reach [level] (level 1 = 0).
  static int xpToReach(int level) => 6 * (level - 1) * (level - 1);

  static const Map<HeroWeaponRange, double> weaponRanges = {
    HeroWeaponRange.melee: 2.6,
    HeroWeaponRange.reach: 3.6,
    HeroWeaponRange.ranged: 6.0,
  };

  /// Weapons that strike several targets per hit.
  static const Map<String, int> weaponTargetCounts = {
    'ranger_twinshot': 2,
    'flame_dualblades': 2,
    'shadow_twinfangs': 2,
    'storm_halberd': 3,
  };

  /// Applies a weapon of the hero's own roster; unknown or foreign weapons
  /// fall back to the hero's starting weapon.
  void equipWeapon(ArenaHeroState hero, String? weaponId) {
    final def = archerFmHeroes.firstWhere((d) => d.id.name == hero.heroId);
    final weapon = def.weapons
        .firstWhere((w) => w.id == weaponId, orElse: () => def.weapons.first);
    hero
      ..weaponId = weapon.id
      ..weaponNameAr = weapon.nameAr
      ..weaponMultiplier = weapon.damageMultiplier
      ..weaponRange = weaponRanges[weapon.range]!
      ..weaponCooldown = weapon.cooldownMs / 1000
      ..weaponTargets = weaponTargetCounts[weapon.id] ?? 1;
  }

  double damageScale(ArenaHeroState hero) =>
      1 + 0.03 * (hero.level - 1) + hero.gearAttack / 100;

  /// Basic-attack reach. Provisional: identical for every hero until the
  /// owner approves per-weapon ranges.
  double rangeFor(ArenaHeroState hero) => hero.weaponRange;

  /// XP for killing a monster. Provisional values, tougher units pay more.
  int _xpForMonster(MonsterUnit unit) {
    switch (unit.type) {
      case MonsterType.blindStalker:
        return 10;
      case MonsterType.werewolf:
        return 14;
      case MonsterType.bogMonster:
        return 16;
      case MonsterType.stoneGolem:
        return 22;
    }
  }

  /// Plan: hero progression happens outside matches only. XP earned here
  /// is credited to the permanent hero level after the match; the level
  /// (and so HP and unlocked abilities) stays fixed during the match.
  void grantXp(ArenaHeroState hero, int amount) {
    if (amount > 0) hero.xp += amount;
  }

  /// step == null: bots (cycles combo). step given: from Hero3D strike.
  /// The combo is always 5 hits; the 5th is an area hit.
  bool attackWithHero(ArenaHeroState hero, {int? step}) {
    if (!hero.isAlive || winnerId != null || _isDisabled(hero.id)) {
      return false;
    }
    const combo = 5;
    var s = step ?? hero.comboStep;
    if (step == null) hero.comboStep = (hero.comboStep + 1) % combo;
    s = s.clamp(0, combo - 1).toInt();
    final dmg = comboDamage[s] * damageScale(hero) * hero.weaponMultiplier;
    if (s == combo - 1) {
      return _damageArea(hero, hero.x, hero.y, 3.2, dmg) > 0;
    }
    if (!_attackNearest(hero, dmg)) return false;
    // Multi-target weapons also strike the next nearest enemies in reach.
    if (hero.weaponTargets > 1) {
      final extra = _enemiesNear(hero, hero.x, hero.y, rangeFor(hero))
          .where((t) => t is! ArenaCrystal)
          .skip(1)
          .take(hero.weaponTargets - 1)
          .where((t) => map.lineOfSight(hero.x, hero.y, _posX(t), _posY(t)));
      for (final t in extra.toList()) {
        _hit(hero, t, dmg * 0.7);
      }
    }
    return true;
  }

  /// Ability names per hero, matching lib/game/heroes/hero_roster.dart.
  static const Map<String, List<String>> abilityNamesAr = {
    'ranger': ['وابل النجوم', 'السهم الثاقب', 'حارس الغابة', 'القنص الأسطوري'],
    'flame': ['ثوران الجحيم', 'مذنب اللهب', 'وسم الاحتراق', 'صحوة العنقاء'],
    'shadow': ['اختفاء قاتل', 'تقاطع الظلال', 'سم العتمة', 'حكم الظلام'],
    'storm': ['صاعقة السماء', 'سلسلة الرعد', 'حقل العاصفة', 'طوفان البرق'],
  };

  double ultimateEnergyCost(int slot) =>
      ArenaBalance.ultimateEnergyCost[(slot - 1).clamp(0, 3)];

  bool canUseUltimate(ArenaHeroState hero, int slot) {
    if (slot < 1 || slot > 4) return false;
    final i = slot - 1;
    return hero.isAlive &&
        !isOver &&
        !_isDisabled(hero.id) &&
        hero.level >= ultUnlockLevels[i] &&
        hero.ultCooldowns[i] <= 0 &&
        hero.energy >= ultimateEnergyCost(slot);
  }

  /// Plan: four abilities per hero, unlocked at 1/10/20/30, each with its
  /// own cooldown and energy cost. Every hero's abilities behave differently.
  bool ultimateWithHero(ArenaHeroState hero, int slot) {
    if (!canUseUltimate(hero, slot)) return false;
    final i = slot - 1;
    hero.ultCooldowns[i] = ultCooldownSeconds[i];
    hero.energy -= ultimateEnergyCost(slot);
    final dmg = ultDamage[i] * damageScale(hero);
    final r = ultRadius[i];
    final aim = _aimPoint(hero, 10);
    StatusEffect burn(double dps) => StatusEffect(
        kind: StatusKind.burn,
        remaining: 4,
        damagePerSecond: dps,
        sourceOwnerId: hero.ownerId);
    StatusEffect poison(double dps) => StatusEffect(
        kind: StatusKind.poison,
        remaining: 6,
        damagePerSecond: dps,
        sourceOwnerId: hero.ownerId);
    StatusEffect control(StatusKind kind, double seconds) => StatusEffect(
        kind: kind, remaining: seconds, sourceOwnerId: hero.ownerId);

    switch ('${hero.heroId}:$slot') {
      // Ranger: ranged precision.
      case 'ranger:1':
        _hitArea(hero, aim.$1, aim.$2, r * 0.7, dmg);
      case 'ranger:2':
        _hitLine(hero, 12, 1.2, dmg * 1.2);
      case 'ranger:3':
        _hitArea(hero, hero.x, hero.y, r * 0.8, dmg * 0.8,
            effect: () => control(StatusKind.stun, 1.5));
      case 'ranger:4':
        final t = _pickEnemy(hero, 12, strongest: true);
        if (t != null) _hit(hero, t, dmg * 2.2);
      // Flame: burning area damage.
      case 'flame:1':
        _hitArea(hero, hero.x, hero.y, r * 0.8, dmg * 0.8,
            effect: () => burn(dmg * 0.08));
      case 'flame:2':
        _hitArea(hero, aim.$1, aim.$2, r * 0.6, dmg * 1.1,
            effect: () => burn(dmg * 0.08));
      case 'flame:3':
        _hitLine(hero, 8, 2.0, dmg * 0.7, effect: () => burn(dmg * 0.12));
      case 'flame:4':
        _hitArea(hero, hero.x, hero.y, r, dmg * 1.3,
            effect: () => burn(dmg * 0.1));
      // Shadow: mobility, poison, executions.
      case 'shadow:1':
        _blink(hero, 6);
        hero.protectionRemaining = math.max(hero.protectionRemaining, 1.5);
        _hitArea(hero, hero.x, hero.y, r * 0.5, dmg);
      case 'shadow:2':
        _hitArea(hero, hero.x, hero.y, r * 0.6, dmg,
            effect: () => poison(dmg * 0.06));
      case 'shadow:3':
        _hitArea(hero, aim.$1, aim.$2, r * 0.6, dmg * 0.5,
            effect: () => poison(dmg * 0.15));
      case 'shadow:4':
        final t = _pickEnemy(hero, 9, weakest: true);
        if (t != null) _hit(hero, t, dmg * 2.5);
      // Storm: chains and crowd control.
      case 'storm:1':
        final t = _pickEnemy(hero, 10);
        if (t != null) {
          _hit(hero, t, dmg * 1.3, effect: () => control(StatusKind.stun, 1.2));
        }
      case 'storm:2':
        for (final t in _enemiesNear(hero, hero.x, hero.y, 9).take(5)) {
          _hit(hero, t, dmg * 0.75);
        }
      case 'storm:3':
        _hitArea(hero, aim.$1, aim.$2, r * 0.7, dmg * 0.6,
            effect: () => control(StatusKind.freeze, 2));
      case 'storm:4':
        _hitArea(hero, hero.x, hero.y, r, dmg * 1.2,
            effect: () => control(StatusKind.stun, 1.5));
      default:
        _damageArea(hero, hero.x, hero.y, r, dmg);
    }
    final name = abilityNamesAr[hero.heroId]?[i] ?? 'القدرة $slot';
    addEvent('${hero.ownerId}: $name');
    return true;
  }

  double _posX(Object t) => switch (t) {
        MonsterUnit u => u.positionX,
        ArenaHeroState h => h.x,
        ArenaCrystal c => c.x,
        _ => 0,
      };
  double _posY(Object t) => switch (t) {
        MonsterUnit u => u.positionY,
        ArenaHeroState h => h.y,
        ArenaCrystal c => c.y,
        _ => 0,
      };

  /// Living enemies of [hero] within [radius] of a point, nearest first.
  List<Object> _enemiesNear(
      ArenaHeroState hero, double cx, double cy, double radius) {
    final r2 = radius * radius;
    final found = <(double, Object)>[];
    void consider(Object t) {
      final dx = _posX(t) - cx, dy = _posY(t) - cy;
      final d2 = dx * dx + dy * dy;
      if (d2 <= r2) found.add((d2, t));
    }

    for (final u in _runtime.liveUnits) {
      if (u.isAlive && u.ownerId != hero.ownerId) consider(u);
    }
    for (final h in heroes) {
      if (h.isAlive && h.ownerId != hero.ownerId) consider(h);
    }
    for (final c in map.crystals) {
      if (c.isAlive && c.ownerId != hero.ownerId) consider(c);
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  Object? _pickEnemy(ArenaHeroState hero, double radius,
      {bool strongest = false, bool weakest = false}) {
    final list = _enemiesNear(hero, hero.x, hero.y, radius)
        .where((t) => t is! ArenaCrystal)
        .toList();
    if (list.isEmpty) {
      final crystals = _enemiesNear(hero, hero.x, hero.y, radius);
      return crystals.isEmpty ? null : crystals.first;
    }
    double hp(Object t) => switch (t) {
          MonsterUnit u => u.health,
          ArenaHeroState h => h.health.toDouble(),
          _ => 0,
        };
    if (strongest) list.sort((a, b) => hp(b).compareTo(hp(a)));
    if (weakest) list.sort((a, b) => hp(a).compareTo(hp(b)));
    return list.first;
  }

  /// Nearest enemy within [range], or a point ahead of the hero.
  (double, double) _aimPoint(ArenaHeroState hero, double range) {
    final t = _pickEnemy(hero, range);
    if (t != null) return (_posX(t), _posY(t));
    return (hero.x + hero.facingX * 5, hero.y + hero.facingY * 5);
  }

  void _hitArea(
      ArenaHeroState hero, double cx, double cy, double radius, double dmg,
      {StatusEffect Function()? effect}) {
    for (final t in _enemiesNear(hero, cx, cy, radius)) {
      _hit(hero, t, dmg, effect: effect);
    }
  }

  /// Everything in a strip [length] long and [width] wide ahead of the hero.
  void _hitLine(ArenaHeroState hero, double length, double width, double dmg,
      {StatusEffect Function()? effect}) {
    final fx = hero.facingX, fy = hero.facingY;
    for (final t in _enemiesNear(hero, hero.x, hero.y, length)) {
      final dx = _posX(t) - hero.x, dy = _posY(t) - hero.y;
      final along = dx * fx + dy * fy;
      final across = (dx * fy - dy * fx).abs();
      if (along >= 0 && along <= length && across <= width / 2) {
        _hit(hero, t, dmg, effect: effect);
      }
    }
  }

  void _blink(ArenaHeroState hero, double distance) {
    for (var d = distance; d > 0.5; d -= 0.5) {
      final nx = hero.x + hero.facingX * d, ny = hero.y + hero.facingY * d;
      if (map.walkableAt(nx, ny)) {
        hero
          ..x = nx
          ..y = ny
          ..clearPath();
        return;
      }
    }
  }

  /// One ability hit with kill rewards and an optional lingering effect.
  void _hit(ArenaHeroState hero, Object target, double dmg,
      {StatusEffect Function()? effect}) {
    switch (target) {
      case MonsterUnit unit:
        if (unit.applyDamage(dmg)) {
          grantXp(hero, _xpForMonster(unit));
          _addScore(hero.ownerId, scoreMonsterKill);
          addResources(
              hero.ownerId, ArenaBalance.monsterKillResources(unit.stats));
        } else if (effect != null) {
          applyStatus(unit.id, effect());
        }
      case ArenaHeroState other:
        if (other.applyDamage(dmg)) {
          _onHeroDeath(other, killerOwnerId: hero.ownerId);
          grantXp(hero, 50);
          _addScore(hero.ownerId, scoreHeroKill);
          addEvent('أسقط ${hero.ownerId} البطل ${other.ownerId}');
        } else if (effect != null && !other.isProtected) {
          applyStatus(other.id, effect());
        }
      case ArenaCrystal crystal:
        if (crystal.applyDamage(dmg)) {
          _onCrystalDestroyed(crystal);
          grantXp(hero, 40);
          _addScore(hero.ownerId, scoreCrystal);
        }
    }
  }

  int _damageArea(
      ArenaHeroState hero, double cx, double cy, double radius, double dmg) {
    final r2 = radius * radius;
    var hits = 0;
    for (final unit in _runtime.liveUnits.toList()) {
      if (!unit.isAlive || unit.ownerId == hero.ownerId) continue;
      final dx = unit.positionX - cx, dy = unit.positionY - cy;
      if (dx * dx + dy * dy > r2) continue;
      hits++;
      if (unit.applyDamage(dmg)) {
        grantXp(hero, _xpForMonster(unit));
        _addScore(hero.ownerId, scoreMonsterKill);
        addResources(
            hero.ownerId, ArenaBalance.monsterKillResources(unit.stats));
      }
    }
    for (final other in heroes) {
      if (other.ownerId == hero.ownerId || !other.isAlive) continue;
      final dx = other.x - cx, dy = other.y - cy;
      if (dx * dx + dy * dy > r2) continue;
      hits++;
      if (other.applyDamage(dmg)) {
        _onHeroDeath(other, killerOwnerId: hero.ownerId);
        grantXp(hero, 50);
        _addScore(hero.ownerId, scoreHeroKill);
        addEvent('أسقط ${hero.ownerId} البطل ${other.ownerId}');
      }
    }
    for (final c in map.crystals) {
      if (!c.isAlive || c.ownerId == hero.ownerId) continue;
      final dx = c.x - cx, dy = c.y - cy;
      if (dx * dx + dy * dy > r2) continue;
      hits++;
      if (c.applyDamage(dmg)) {
        _onCrystalDestroyed(c);
        grantXp(hero, 40);
        _addScore(hero.ownerId, scoreCrystal);
      }
    }
    for (final p in map.players) {
      if (p.id == hero.ownerId) continue;
      if (isCastleDestroyed(p.id) || !isCastleVulnerable(p.id)) continue;
      if (_distToRect(p.castle, cx, cy) > radius) continue;
      hits++;
      damageCastle(hero, p.id, dmg);
    }
    return hits;
  }

  bool _attackNearest(ArenaHeroState hero, double dmg) {
    final range = rangeFor(hero);
    final range2 = range * range;
    MonsterUnit? monster;
    ArenaHeroState? enemy;
    ArenaCrystal? crystal;
    var best = double.infinity;

    for (final unit in _runtime.liveUnits) {
      if (!unit.isAlive || unit.ownerId == hero.ownerId) continue;
      final dx = unit.positionX - hero.x, dy = unit.positionY - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 > range2 || d2 >= best) continue;
      if (!map.lineOfSight(hero.x, hero.y, unit.positionX, unit.positionY))
        continue;
      monster = unit;
      enemy = null;
      crystal = null;
      best = d2;
    }
    for (final other in heroes) {
      if (other.ownerId == hero.ownerId || !other.isAlive) continue;
      final dx = other.x - hero.x, dy = other.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 > range2 || d2 >= best) continue;
      if (!map.lineOfSight(hero.x, hero.y, other.x, other.y)) continue;
      enemy = other;
      monster = null;
      crystal = null;
      best = d2;
    }
    for (final c in map.crystals) {
      if (!c.isAlive || c.ownerId == hero.ownerId) continue;
      final dx = c.x - hero.x, dy = c.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 > range2 || d2 >= best) continue;
      if (!map.lineOfSight(hero.x, hero.y, c.x, c.y)) continue;
      crystal = c;
      monster = null;
      enemy = null;
      best = d2;
    }

    String? castleOwner;
    for (final p in map.players) {
      if (p.id == hero.ownerId) continue;
      if (isCastleDestroyed(p.id) || !isCastleVulnerable(p.id)) continue;
      final d = _distToRect(p.castle, hero.x, hero.y);
      final d2 = d * d;
      if (d2 > range2 || d2 >= best) continue;
      castleOwner = p.id;
      monster = null;
      enemy = null;
      crystal = null;
      best = d2;
    }
    if (castleOwner != null) {
      damageCastle(hero, castleOwner, dmg);
      return true;
    }

    if (monster != null) {
      if (monster.applyDamage(dmg)) {
        grantXp(hero, _xpForMonster(monster));
        _addScore(hero.ownerId, scoreMonsterKill);
        addResources(
            hero.ownerId, ArenaBalance.monsterKillResources(monster.stats));
        addEvent('أسقط البطل ${campLabelForUnit(monster)}');
      }
      return true;
    }
    if (enemy != null) {
      if (enemy.applyDamage(dmg)) {
        _onHeroDeath(enemy, killerOwnerId: hero.ownerId);
        grantXp(hero, 50);
        _addScore(hero.ownerId, scoreHeroKill);
        addEvent('أسقط ${hero.ownerId} البطل ${enemy.ownerId}');
      }
      return true;
    }
    if (crystal != null) {
      if (crystal.applyDamage(dmg)) {
        _onCrystalDestroyed(crystal);
        grantXp(hero, 40);
        _addScore(hero.ownerId, scoreCrystal);
      }
      return true;
    }
    return false;
  }

  /// Convenience used by tests and the HUD.
  ArenaCrystal? nearestEnemyCrystal(ArenaHeroState hero) {
    ArenaCrystal? best;
    var bestDistance = double.infinity;
    for (final crystal in map.crystals) {
      if (!crystal.isAlive || crystal.ownerId == hero.ownerId) continue;
      final dx = crystal.x - hero.x;
      final dy = crystal.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDistance) {
        best = crystal;
        bestDistance = d2;
      }
    }
    return best;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _combatLoop.clear();
  }
}
