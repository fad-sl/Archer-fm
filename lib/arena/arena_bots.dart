import 'dart:math' as math;
import 'arena_match.dart';

/// Simple AI for every hero except the local one.
class ArenaBots {
  ArenaBots(this.match);

  final ArenaMatch match;
  final Map<String, double> _think = {};
  final Map<String, double> _cooldown = {};

  void update(double dt) {
    if (match.winnerId != null) return;
    for (final hero in match.heroes) {
      if (identical(hero, match.localHero)) continue;
      if (!hero.isAlive || match.isEliminated(hero.ownerId)) continue;

      _cooldown[hero.id] = math.max(0, (_cooldown[hero.id] ?? 0) - dt);
      _think[hero.id] = (_think[hero.id] ?? 0) - dt;

      double? tx;
      double? ty;
      var best = 36.0;
      for (final other in match.heroes) {
        if (other.ownerId == hero.ownerId || !other.isAlive) continue;
        final dx = other.x - hero.x;
        final dy = other.y - hero.y;
        final d2 = dx * dx + dy * dy;
        if (d2 < best) {
          best = d2;
          tx = other.x;
          ty = other.y;
        }
      }
      if (tx == null) {
        final crystal = match.nearestEnemyCrystal(hero);
        if (crystal == null) continue;
        tx = crystal.x;
        ty = crystal.y;
      }

      final dx = tx - hero.x;
      final dy = ty! - hero.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 0.001) continue;

      if (dist <= match.rangeFor(hero) - 0.5) {
        hero.clearPath();
        hero.facingX = dx / dist;
        hero.facingY = dy / dist;
        if ((_cooldown[hero.id] ?? 0) <= 0) {
          match.attackWithHero(hero);
          _cooldown[hero.id] = 0.6;
        }
      } else if ((_think[hero.id] ?? 0) <= 0) {
        match.moveHeroTo(hero, tx, ty);
        _think[hero.id] = 1.5;
      }
    }
  }
}
