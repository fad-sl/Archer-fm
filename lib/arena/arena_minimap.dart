import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'arena_map.dart';
import 'arena_match.dart';

/// Plan: a minimap where crystals and mines stay visible even when far away;
/// unexplored areas stay dark; enemies appear only when in vision.
class ArenaMinimap extends StatelessWidget {
  const ArenaMinimap({
    super.key,
    required this.match,
    required this.terrain,
    this.size = 112,
    this.onTapWorld,
  });

  final ArenaMatch match;
  final ui.Picture terrain;
  final double size;
  final void Function(double x, double y)? onTapWorld;

  /// Top-down terrain picture in a 96x96 unit square, built once per map.
  static ui.Picture buildTerrain(ArenaMap map) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var row = 0; row < ArenaMap.size; row++) {
      for (var col = 0; col < ArenaMap.size; col++) {
        final color = switch (map.charAt(col, row)) {
          '~' => const Color(0xFF2F6D8E),
          '=' => const Color(0xFFC9A86A),
          'B' || 'b' => const Color(0xFF8B5A2B),
          '.' => Color(map
              .biomeAt(col - ArenaMap.halfExtent + 0.5,
                  ArenaMap.halfExtent - row - 0.5)
              .ground
              .$1),
          ':' => const Color(0xFF6D6255),
          _ => const Color(0xFF3A3A3A),
        };
        canvas.drawRect(Rect.fromLTWH(col.toDouble(), row.toDouble(), 1, 1),
            Paint()..color = color);
      }
    }
    return recorder.endRecording();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('arena-minimap'),
      onTapUp: onTapWorld == null
          ? null
          : (d) {
              final s = ArenaMap.size / size;
              onTapWorld!(d.localPosition.dx * s - ArenaMap.halfExtent,
                  ArenaMap.halfExtent - d.localPosition.dy * s);
            },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white54),
          color: Colors.black,
        ),
        child: CustomPaint(
          painter: _MinimapPainter(match, terrain),
          size: Size.square(size),
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.match, this.terrain);

  final ArenaMatch match;
  final ui.Picture terrain;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / ArenaMap.size;
    Offset p(double x, double y) =>
        Offset((x + ArenaMap.halfExtent) * k, (ArenaMap.halfExtent - y) * k);

    canvas.save();
    canvas.scale(k);
    canvas.drawPicture(terrain);
    canvas.restore();

    final fog = match.fog;
    final fogPaint = Paint()..color = const Color(0xE0000000);
    for (var r = 0; r < fog.columns; r++) {
      for (var c = 0; c < fog.columns; c++) {
        if (fog.isRevealedCell(c, r)) continue;
        canvas.drawRect(
            Rect.fromLTWH(c * fog.cellSize * k, r * fog.cellSize * k,
                fog.cellSize * k + 0.5, fog.cellSize * k + 0.5),
            fogPaint);
      }
    }

    final colors = {
      for (final pl in match.map.players) pl.id: Color(pl.colorValue),
    };
    final me = match.localHero.ownerId;

    // Mines and crystals are always shown.
    for (final mine in match.mines) {
      final c = p(mine.x, mine.y);
      canvas.drawRect(Rect.fromCenter(center: c, width: 6, height: 6),
          Paint()..color = colors[mine.ownerId] ?? Colors.white70);
    }
    for (final crystal in match.map.crystals) {
      if (!crystal.isAlive) continue;
      canvas.drawCircle(p(crystal.x, crystal.y), 2.2,
          Paint()..color = colors[crystal.ownerId] ?? Colors.white);
    }

    for (final unit in match.liveMonsters) {
      final own = unit.ownerId == me;
      if (!own && !match.visibleToLocal(unit.positionX, unit.positionY)) {
        continue;
      }
      canvas.drawCircle(p(unit.positionX, unit.positionY), 1.2,
          Paint()..color = colors[unit.ownerId] ?? Colors.redAccent);
    }
    for (final hero in match.heroes) {
      if (!hero.isAlive) continue;
      final own = hero.ownerId == me;
      if (!own && !match.visibleToLocal(hero.x, hero.y)) continue;
      final c = p(hero.x, hero.y);
      canvas.drawCircle(c, own ? 3.5 : 3, Paint()..color = Colors.white);
      canvas.drawCircle(c, own ? 2.5 : 2,
          Paint()..color = colors[hero.ownerId] ?? Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) => true;
}
