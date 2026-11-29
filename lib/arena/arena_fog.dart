import 'arena_map.dart';

/// Fog of war for one player (plan: unexplored areas are hidden and stay
/// revealed once discovered). Uses a coarse grid so updates stay cheap.
class ArenaFog {
  ArenaFog({this.cellSize = 4})
      : columns = (ArenaMap.size / cellSize).ceil(),
        _revealed = List<bool>.filled(
            (ArenaMap.size / cellSize).ceil() *
                (ArenaMap.size / cellSize).ceil(),
            false);

  final int cellSize;
  final int columns;
  final List<bool> _revealed;

  /// Increments whenever new cells are revealed (for cached drawing).
  int revision = 0;

  int get revealedCount => _revealed.where((r) => r).length;
  int get totalCells => _revealed.length;

  int _col(double x) => ((x + ArenaMap.halfExtent) / cellSize).floor();
  int _row(double y) => ((ArenaMap.halfExtent - y) / cellSize).floor();

  bool _inside(int c, int r) => c >= 0 && r >= 0 && c < columns && r < columns;

  bool isRevealedCell(int col, int row) =>
      _inside(col, row) && _revealed[row * columns + col];

  bool isRevealed(double x, double y) => isRevealedCell(_col(x), _row(y));

  /// World-space centre of a fog cell.
  (double, double) cellCenter(int col, int row) => (
        -ArenaMap.halfExtent + (col + 0.5) * cellSize,
        ArenaMap.halfExtent - (row + 0.5) * cellSize,
      );

  void reveal(double x, double y, double radius) {
    final reach = (radius / cellSize).ceil() + 1;
    final c0 = _col(x), r0 = _row(y);
    var changed = false;
    for (var r = r0 - reach; r <= r0 + reach; r++) {
      for (var c = c0 - reach; c <= c0 + reach; c++) {
        if (!_inside(c, r)) continue;
        final center = cellCenter(c, r);
        final dx = center.$1 - x, dy = center.$2 - y;
        if (dx * dx + dy * dy > radius * radius) continue;
        final i = r * columns + c;
        if (!_revealed[i]) {
          _revealed[i] = true;
          changed = true;
        }
      }
    }
    if (changed) revision++;
  }
}
