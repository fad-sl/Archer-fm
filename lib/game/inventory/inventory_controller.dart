import 'package:flutter/foundation.dart';

import 'inventory.dart';
import 'inventory_sync.dart';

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

  InventorySync? _sync;

  /// Connects the account copy (when signed in) and reconciles once.
  Future<void> attachSync(InventorySync sync) async {
    _sync = sync;
    try {
      final local = await load();
      final chosen = await sync.reconcile(local);
      if (!identical(chosen, local)) {
        _inventory = chosen;
        await _store.save(chosen);
        notifyListeners();
      }
    } catch (error) {
      debugPrint('Inventory sync unavailable (offline?): $error');
    }
  }

  /// Applies [change] and persists the result, then uploads when signed in.
  Future<T> mutate<T>(T Function(Inventory inventory) change) async {
    final inv = await load();
    final result = change(inv);
    notifyListeners();
    try {
      await _store.save(inv);
      await InventorySync.markDirty();
    } catch (error) {
      debugPrint('Inventory save failed: $error');
    }
    final sync = _sync;
    if (sync != null) {
      sync.upload(inv).then((replacement) async {
        if (replacement != null && !identical(replacement, _inventory)) {
          _inventory = replacement;
          await _store.save(replacement);
          notifyListeners();
        }
      }).catchError((Object e) => debugPrint('Inventory upload failed: $e'));
    }
    return result;
  }
}
