import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Low-level playback, swappable in tests where no audio plugin exists.
abstract class GameAudioBackend {
  Future<void> playEffect(String assetPath, double volume);
  Future<void> startLoop(String assetPath, double volume);
  Future<void> stopLoop();
}

class AudioplayersBackend implements GameAudioBackend {
  AudioplayersBackend({int effectVoices = 6})
      : _voices = List.generate(effectVoices,
            (_) => AudioPlayer()..setReleaseMode(ReleaseMode.stop));

  final List<AudioPlayer> _voices;
  final AudioPlayer _music = AudioPlayer();
  int _next = 0;

  @override
  Future<void> playEffect(String assetPath, double volume) async {
    final player = _voices[_next];
    _next = (_next + 1) % _voices.length;
    await player.stop();
    await player.play(AssetSource(assetPath), volume: volume);
  }

  @override
  Future<void> startLoop(String assetPath, double volume) async {
    await _music.setReleaseMode(ReleaseMode.loop);
    await _music.play(AssetSource(assetPath), volume: volume);
  }

  @override
  Future<void> stopLoop() => _music.stop();
}

class SilentAudioBackend implements GameAudioBackend {
  final List<String> played = [];
  String? loop;

  @override
  Future<void> playEffect(String assetPath, double volume) async =>
      played.add(assetPath);

  @override
  Future<void> startLoop(String assetPath, double volume) async =>
      loop = assetPath;

  @override
  Future<void> stopLoop() async => loop = null;
}

/// Game sound effects and music with independent on/off switches
/// (plan: "Music and sound effects can be toggled independently").
class GameAudio {
  GameAudio({GameAudioBackend? backend, DateTime Function()? clock})
      : _backend = backend,
        _clock = clock ?? DateTime.now;

  /// Silent until [main] installs the real backend, so widget tests never
  /// touch the audio plugin.
  static GameAudio instance = GameAudio(backend: SilentAudioBackend());

  static const String musicAsset = 'audio/music/battle_loop.wav';
  static const Set<String> effects = {
    'boom',
    'charge',
    'death',
    'hit',
    'hurt',
    'step',
    'swish',
  };
  static const String _musicKey = 'audio.music_enabled';
  static const String _sfxKey = 'audio.sfx_enabled';

  /// The same effect is not restarted more often than this.
  static const Duration minEffectGap = Duration(milliseconds: 70);

  GameAudioBackend? _backend;
  final DateTime Function() _clock;
  final Map<String, DateTime> _lastPlayed = {};

  bool musicEnabled = true;
  bool effectsEnabled = true;
  bool _musicPlaying = false;
  bool get isMusicPlaying => _musicPlaying;

  GameAudioBackend? get _safeBackend {
    if (_backend != null) return _backend;
    try {
      return _backend = AudioplayersBackend();
    } catch (error) {
      debugPrint('GameAudio disabled: $error');
      return null;
    }
  }

  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      musicEnabled = prefs.getBool(_musicKey) ?? true;
      effectsEnabled = prefs.getBool(_sfxKey) ?? true;
    } catch (error) {
      debugPrint('GameAudio preferences unavailable: $error');
    }
  }

  Future<void> _save(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (error) {
      debugPrint('GameAudio could not save $key: $error');
    }
  }

  Future<void> setMusicEnabled(bool enabled) async {
    musicEnabled = enabled;
    await _save(_musicKey, enabled);
    if (!enabled) await stopMusic();
  }

  Future<void> setEffectsEnabled(bool enabled) async {
    effectsEnabled = enabled;
    await _save(_sfxKey, enabled);
  }

  /// Plays a named effect; returns whether playback was requested.
  bool effect(String name, {double volume = 0.8}) {
    if (!effectsEnabled || !effects.contains(name)) return false;
    final now = _clock();
    final last = _lastPlayed[name];
    if (last != null && now.difference(last) < minEffectGap) return false;
    _lastPlayed[name] = now;
    final backend = _safeBackend;
    if (backend == null) return false;
    backend
        .playEffect('audio/flame/$name.wav', volume)
        .catchError((Object e) => debugPrint('effect $name failed: $e'));
    return true;
  }

  Future<void> startMusic({double volume = 0.35}) async {
    if (!musicEnabled || _musicPlaying) return;
    final backend = _safeBackend;
    if (backend == null) return;
    _musicPlaying = true;
    try {
      await backend.startLoop(musicAsset, volume);
    } catch (error) {
      _musicPlaying = false;
      debugPrint('music failed: $error');
    }
  }

  Future<void> stopMusic() async {
    if (!_musicPlaying) return;
    _musicPlaying = false;
    try {
      await _backend?.stopLoop();
    } catch (error) {
      debugPrint('music stop failed: $error');
    }
  }
}
