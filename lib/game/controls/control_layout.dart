import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Player-adjustable in-match control layout (plan: players can adjust the
/// control buttons' size and position; movement left, attack/abilities right).
class ControlLayout {
  ControlLayout._();

  static const double minScale = 0.7;
  static const double maxScale = 1.5;
  static const double maxOffset = 80;

  static double scale = 1.0;
  static double bottomOffset = 10;
  static double sideOffset = 10;

  /// Off by default: joystick on the left, attack on the right.
  static bool swapSides = false;

  static const String _prefix = 'controls.';

  static void set({
    double? scale,
    double? bottomOffset,
    double? sideOffset,
    bool? swapSides,
  }) {
    if (scale != null) {
      ControlLayout.scale = scale.clamp(minScale, maxScale).toDouble();
    }
    if (bottomOffset != null) {
      ControlLayout.bottomOffset =
          bottomOffset.clamp(0.0, maxOffset).toDouble();
    }
    if (sideOffset != null) {
      ControlLayout.sideOffset = sideOffset.clamp(0.0, maxOffset).toDouble();
    }
    if (swapSides != null) ControlLayout.swapSides = swapSides;
  }

  static void reset() =>
      set(scale: 1.0, bottomOffset: 10, sideOffset: 10, swapSides: false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      set(
        scale: prefs.getDouble('${_prefix}scale'),
        bottomOffset: prefs.getDouble('${_prefix}bottom'),
        sideOffset: prefs.getDouble('${_prefix}side'),
        swapSides: prefs.getBool('${_prefix}swap'),
      );
    } catch (error) {
      debugPrint('Control layout unavailable: $error');
    }
  }

  static Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('${_prefix}scale', scale);
      await prefs.setDouble('${_prefix}bottom', bottomOffset);
      await prefs.setDouble('${_prefix}side', sideOffset);
      await prefs.setBool('${_prefix}swap', swapSides);
    } catch (error) {
      debugPrint('Control layout not saved: $error');
    }
  }
}
