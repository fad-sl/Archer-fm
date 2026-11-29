import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plan: target mid-range and lower-end devices with adaptive graphics.
enum GraphicsQuality { auto, high, low }

extension GraphicsQualityText on GraphicsQuality {
  String get nameAr => const {
        GraphicsQuality.auto: 'تلقائي',
        GraphicsQuality.high: 'عالية',
        GraphicsQuality.low: 'منخفضة',
      }[this]!;
}

class GraphicsSettings {
  GraphicsSettings._();

  static GraphicsQuality quality = GraphicsQuality.auto;
  static const String _key = 'graphics.quality';

  /// Average frame time above this (about 33 fps) switches auto to low.
  static const double slowFrameSeconds = 0.030;
  static const double slowForSeconds = 3;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_key);
      quality =
          GraphicsQuality.values.where((q) => q.name == name).firstOrNull ??
              GraphicsQuality.auto;
    } catch (error) {
      debugPrint('Graphics settings unavailable: $error');
    }
  }

  static Future<void> set(GraphicsQuality value) async {
    quality = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value.name);
    } catch (_) {}
  }
}

/// Tracks frame times and decides when "auto" should drop to low quality.
class AdaptiveQuality {
  double _average = 1 / 60;
  double _slowTime = 0;
  bool _autoLow = false;

  bool get isLow => switch (GraphicsSettings.quality) {
        GraphicsQuality.low => true,
        GraphicsQuality.high => false,
        GraphicsQuality.auto => _autoLow,
      };

  void addFrame(double seconds) {
    if (!seconds.isFinite || seconds <= 0) return;
    _average = _average * 0.9 + seconds * 0.1;
    if (_average > GraphicsSettings.slowFrameSeconds) {
      _slowTime += seconds;
      if (_slowTime >= GraphicsSettings.slowForSeconds) _autoLow = true;
    } else {
      _slowTime = 0;
    }
  }
}
