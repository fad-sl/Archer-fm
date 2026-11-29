import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/game/inventory/equipment.dart';
import 'package:archer_fm/game/inventory/inventory.dart';
import 'package:archer_fm/game/inventory/inventory_controller.dart';
import 'package:archer_fm/game/inventory/inventory_sync.dart';

/// Mirrors load_inventory/save_inventory from the SQL migration.
class FakeAccount {
  Map<String, dynamic>? data;
  int revision = 0;
  bool offline = false;

  Future<dynamic> call(String fn, Map<String, dynamic> p) async {
    if (offline) throw Exception('SocketException: offline');
    switch (fn) {
      case 'load_inventory':
        return data == null
            ? []
            : [
                {'data': data, 'revision': revision}
              ];
      case 'save_inventory':
        if (p['p_expected_revision'] != revision) {
          throw Exception('revision_conflict');
        }
        data = Map<String, dynamic>.from(p['p_data'] as Map);
        return ++revision;
    }
    throw UnimplementedError(fn);
  }
}

Map<String, dynamic> strongInventory() {
  final inv = Inventory.starter()..coins = 9999;
  inv.heroXp['ranger'] = 5000;
  inv.monsterLevels['werewolf'] = 12;
  return inv.toJson();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('reinstall: a fresh device takes the account copy', () async {
    final account = FakeAccount()
      ..data = strongInventory()
      ..revision = 4;
    final c = InventoryController(store: InventoryStore());
    await c.attachSync(InventorySync(account.call));
    expect(c.inventoryOrNull!.coins, 9999);
    expect(c.inventoryOrNull!.monsterLevel('werewolf'), 12);
  });

  test('first sign-in uploads the local progress', () async {
    final account = FakeAccount();
    final c = InventoryController(store: InventoryStore());
    await c.mutate((i) => i.coins = 777);
    await c.attachSync(InventorySync(account.call));
    expect(account.revision, 1);
    expect(account.data!['coins'], 777);
  });

  test('changes upload after each mutation', () async {
    final account = FakeAccount();
    final c = InventoryController(store: InventoryStore());
    await c.attachSync(InventorySync(account.call));
    await c.mutate((i) => i.materials[UpgradeMaterial.leather] = 5);
    await Future<void>.delayed(Duration.zero);
    expect(account.data!['materials']['leather'], 5);
  });

  test('offline progress is kept and uploaded when back online', () async {
    final account = FakeAccount();
    final c = InventoryController(store: InventoryStore());
    await c.attachSync(InventorySync(account.call));
    account.offline = true;
    await c.mutate((i) => i.coins = 4321);
    await Future<void>.delayed(Duration.zero);
    expect(c.inventoryOrNull!.coins, 4321, reason: 'offline play continues');
    account.offline = false;
    final again = InventoryController(store: InventoryStore());
    await again.attachSync(InventorySync(account.call));
    expect(account.data!['coins'], 4321);
  });

  test('both devices changed: the stronger progress wins', () async {
    final account = FakeAccount();
    final c = InventoryController(store: InventoryStore());
    await c.attachSync(InventorySync(account.call));
    // Another device saves a much stronger inventory meanwhile.
    account
      ..data = strongInventory()
      ..revision = 9;
    // This device keeps playing offline with a small change.
    account.offline = true;
    await c.mutate((i) => i.coins += 1);
    await Future<void>.delayed(Duration.zero);
    account.offline = false;
    final again = InventoryController(store: InventoryStore());
    await again.attachSync(InventorySync(account.call));
    expect(again.inventoryOrNull!.coins, 9999);
    expect(account.revision, 10, reason: 'resolved copy uploaded');
  });
}
