import 'dart:math' as math;

import '../monsters/monster_models.dart';
import 'arena_match.dart';

/// Simple AI for every hero except the local one. Bots use the same economy
/// as the player: they collect resources, capture mines, buy monsters,
/// rebuild crystals and attack.
class ArenaBots {
  ArenaBots(this.match, {math.Random? random})
      : _random = random ?? math.Random();

  final ArenaMatch match;
  final math.Random _random;
  final Map<String, double> _think = {};
  final Map<String, double> _cooldown = {};
  final Map<String, double> _shop = {};

  static const List<MonsterType> _shopping = [
    MonsterType.werewolf,
    MonsterType.blindStalker,
    MonsterType.stoneGolem,
    MonsterType.werewolf,
  ];

  void update(double dt) {
    if (match.isOver) return;
    for (final hero in match.heroes) {
      if (identical(hero, match.localHero)) continue;
      _manageEconomy(hero.ownerId, dt);
      if (!hero.isAlive || match.isHeroDisabled(hero)) continue;

      _cooldown[hero.id] = math.max(0, (_cooldown[hero.id] ?? 0) - dt);
      _think[hero.id] = (_think[hero.id] ?? 0) - dt;

      // Fight enemy heroes that come close.
      final enemy = _nearestEnemyHero(hero, 6);
      if (enemy != null) {
        _engage(hero, enemy.x, enemy.y);
        continue;
      }
      if ((_think[hero.id] ?? 0) > 0) {
        // Keep hitting whatever is in reach while walking.
        _swingIfInRange(hero);
        continue;
      }
      _think[hero.id] = 1.2 + _random.nextDouble() * 0.6;

      final goal = _nearestChest(hero, 15) ??
          _nearestPile(hero, 10) ??
          _nearestUnownedMine(hero, 32) ??
          match.nearestEnemyObjective(hero);
      if (goal == null) continue;
      final dx = goal.$1 - hero.x, dy = goal.$2 - hero.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist <= match.rangeFor(hero) - 0.5) {
        _engage(hero, goal.$1, goal.$2);
      } else if (dist > 0.8) {
        match.moveHeroTo(hero, goal.$1, goal.$2);
      }
    }
  }

  void _manageEconomy(String ownerId, double dt) {
    _shop[ownerId] = (_shop[ownerId] ?? 2) - dt;
    if ((_shop[ownerId] ?? 0) > 0) return;
    _shop[ownerId] = 3 + _random.nextDouble() * 2;
    if (match.aliveCrystalsCount(ownerId) < 7 &&
        match.resourcesOf(ownerId) >= match.rebuildCost(ownerId) + 40) {
      match.rebuildCrystal(ownerId);
      return;
    }
    final type = _shopping[_random.nextInt(_shopping.length)];
    if (match.resourcesOf(ownerId) >= match.monsterPrice(type) + 30) {
      match.buyMonster(ownerId, type);
    }
  }

  void _engage(ArenaHeroState hero, double tx, double ty) {
    final dx = tx - hero.x, dy = ty - hero.y;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist > match.rangeFor(hero) - 0.5) {
      match.moveHeroTo(hero, tx, ty);
      return;
    }
    hero.clearPath();
    if (dist > 0.001) {
      hero.facingX = dx / dist;
      hero.facingY = dy / dist;
    }
    if ((_cooldown[hero.id] ?? 0) <= 0) {
      // Use the strongest ready ability, otherwise a basic attack.
      var used = false;
      for (var slot = 4; slot >= 1 && !used; slot--) {
        used = match.ultimateWithHero(hero, slot);
      }
      if (!used) match.attackWithHero(hero);
      _cooldown[hero.id] = math.max(0.35, hero.weaponCooldown);
    }
  }

  void _swingIfInRange(ArenaHeroState hero) {
    if ((_cooldown[hero.id] ?? 0) > 0) return;
    if (match.attackWithHero(hero)) {
      _cooldown[hero.id] = math.max(0.35, hero.weaponCooldown);
    }
  }

  ArenaHeroState? _nearestEnemyHero(ArenaHeroState hero, double radius) {
    ArenaHeroState? best;
    var bestD = radius * radius;
    for (final other in match.heroes) {
      if (other.ownerId == hero.ownerId || !other.isAlive) continue;
      final dx = other.x - hero.x, dy = other.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestD) {
        bestD = d2;
        best = other;
      }
    }
    return best;
  }

  (double, double)? _nearestPile(ArenaHeroState hero, double radius) {
    if (match.resourcesOf(hero.ownerId) >= match.capacityOf(hero.ownerId)) {
      return null;
    }
    (double, double)? best;
    var bestD = radius * radius;
    for (final pile in match.piles) {
      final dx = pile.x - hero.x, dy = pile.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestD) {
        bestD = d2;
        best = (pile.x, pile.y);
      }
    }
    return best;
  }

  (double, double)? _nearestChest(ArenaHeroState hero, double radius) {
    (double, double)? best;
    var bestD = radius * radius;
    for (final chest in match.mapChests) {
      final dx = chest.x - hero.x, dy = chest.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestD) {
        bestD = d2;
        best = (chest.x, chest.y);
      }
    }
    return best;
  }

  (double, double)? _nearestUnownedMine(ArenaHeroState hero, double radius) {
    (double, double)? best;
    var bestD = radius * radius;
    for (final mine in match.mines) {
      if (mine.ownerId == hero.ownerId) continue;
      final dx = mine.x - hero.x, dy = mine.y - hero.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestD) {
        bestD = d2;
        best = (mine.x, mine.y);
      }
    }
    return best;
  }
}
