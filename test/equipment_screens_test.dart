import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/game/inventory/chests_screen.dart';
import 'package:archer_fm/game/inventory/equipment.dart';
import 'package:archer_fm/game/inventory/equipment_screen.dart';
import 'package:archer_fm/game/inventory/inventory.dart';
import 'package:archer_fm/game/inventory/inventory_controller.dart';

void main() {
  late InventoryController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    controller =
        InventoryController(store: InventoryStore(random: math.Random(4)));
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  testWidgets('equipment screen shows six slots and equips by hero',
      (tester) async {
    await pump(tester, EquipmentScreen(controller: controller));
    for (final slot in EquipmentSlot.values) {
      expect(find.byKey(ValueKey('slot-${slot.name}')), findsOneWidget);
    }
    final inv = controller.inventoryOrNull!;
    final ring = await controller
        .mutate((i) => i.addItem('ring_copper', Rarity.epic)!);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(ValueKey('equip-${ring.uid}')));
    await tester.tap(find.byKey(ValueKey('equip-${ring.uid}')));
    await tester.pumpAndSettle();
    expect(inv.equippedItem('ranger', EquipmentSlot.ring)?.uid, ring.uid);
    expect(find.text('تم التجهيز'), findsOneWidget);
  });

  testWidgets('upgrade without materials explains why', (tester) async {
    await pump(tester, EquipmentScreen(controller: controller));
    final item = await controller.mutate((i) {
      i.coins = 100000;
      return i.addItem('helm_iron', Rarity.common)!;
    });
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(ValueKey('upgrade-${item.uid}')));
    await tester.tap(find.byKey(ValueKey('upgrade-${item.uid}')));
    await tester.pumpAndSettle();
    expect(find.text('المواد غير كافية'), findsOneWidget);
    expect(item.level, 1);
  });

  testWidgets('buying a chest spends coins and shows the reward',
      (tester) async {
    await pump(tester, ChestsScreen(controller: controller));
    final inv = controller.inventoryOrNull!;
    final coinsBefore = inv.coins;
    expect(coinsBefore, greaterThanOrEqualTo(ChestType.wooden.price));
    final itemsBefore = inv.items.length;
    await tester.tap(find.byKey(const ValueKey('buy-wooden')));
    await tester.pumpAndSettle();
    expect(find.textContaining('فتحت'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chest-reward-ok')));
    await tester.pumpAndSettle();
    expect(inv.coins, coinsBefore - ChestType.wooden.price);
    final gotMaterial = UpgradeMaterial.values.any((m) => inv.materialOf(m) > 0);
    expect(inv.items.length > itemsBefore || gotMaterial, isTrue);
    // Golden chest is too expensive for a starter account.
    final golden = tester.widget<FilledButton>(
        find.byKey(const ValueKey('buy-golden')));
    expect(golden.onPressed, isNull);
  });
}
