import 'package:flutter/foundation.dart';

import 'inventory.dart';

/// Shared, lazily loaded inventory for all screens; saves after each change.
class InventoryController extends ChangeNotifier {
  InventoryController({InventoryStore? store})
      : _store = store ?? InventoryStore();

  static InventoryController instance = InventoryController();

  final InventoryStore _store;
  Inventory? _inventory;
  Future<Inventory>? _loading;

  Inventory? get inventoryOrNull => _inventory;

  Future<Inventory> load() {
    final current = _inventory;
    if (current != null) return Future.value(current);
    return _loading ??= _store.load().then((inv) {
      _inventory = inv;
      notifyListeners();
      return inv;
    });
  }

  /// Applies [change] and persists the result.
  Future<T> mutate<T>(T Function(Inventory inventory) change) async {
    final inv = await load();
    final result = change(inv);
    notifyListeners();
    try {
      await _store.save(inv);
    } catch (error) {
      debugPrint('Inventory save failed: $error');
    }
    return result;
  }
}
