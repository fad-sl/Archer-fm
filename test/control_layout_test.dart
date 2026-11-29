import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/arena/arena_screen.dart';
import 'package:archer_fm/game/controls/control_layout.dart';

void main() {
  setUp(() {
    // Asset futures cached by an earlier test never complete in a new one.
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    ControlLayout.reset();
  });
  tearDown(ControlLayout.reset);

  test('values are clamped and survive save/load', () async {
    ControlLayout.set(scale: 9, bottomOffset: -5, sideOffset: 40, swapSides: true);
    expect(ControlLayout.scale, ControlLayout.maxScale);
    expect(ControlLayout.bottomOffset, 0);
    await ControlLayout.save();
    ControlLayout.reset();
    await ControlLayout.load();
    expect(ControlLayout.scale, ControlLayout.maxScale);
    expect(ControlLayout.sideOffset, 40);
    expect(ControlLayout.swapSides, isTrue);
  });

  Future<void> pumpArena(WidgetTester tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ArenaScreen()));
    // The map is read from the asset bundle with real async I/O.
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const ValueKey('arena-attack')).evaluate().isNotEmpty) {
        break;
      }
    }
  }

  testWidgets('joystick on the left and attack on the right by default',
      (tester) async {
    await pumpArena(tester);
    final attack = tester.getCenter(find.byKey(const ValueKey('arena-attack')));
    expect(attack.dx, greaterThan(844 / 2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('swapping sides moves attack to the left', (tester) async {
    ControlLayout.set(swapSides: true);
    await pumpArena(tester);
    final attack = tester.getCenter(find.byKey(const ValueKey('arena-attack')));
    expect(attack.dx, lessThan(844 / 2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('shop buys a monster with match resources', (tester) async {
    await pumpArena(tester);
    await tester.tap(find.byKey(const ValueKey('arena-shop')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('buy-werewolf')));
    await tester.pump();
    expect(find.textContaining('انضم'), findsOneWidget);
    expect(find.textContaining('الجيش 21'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
