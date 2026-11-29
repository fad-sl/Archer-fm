import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:archer_fm/game/audio/game_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SilentAudioBackend backend;
  late DateTime now;
  late GameAudio audio;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = SilentAudioBackend();
    now = DateTime.utc(2026);
    audio = GameAudio(backend: backend, clock: () => now);
  });

  test('effects play the bundled wav and ignore unknown names', () {
    expect(audio.effect('swish'), isTrue);
    expect(backend.played, ['audio/flame/swish.wav']);
    expect(audio.effect('nope'), isFalse);
  });

  test('the same effect is throttled', () {
    expect(audio.effect('hit'), isTrue);
    expect(audio.effect('hit'), isFalse);
    now = now.add(GameAudio.minEffectGap);
    expect(audio.effect('hit'), isTrue);
  });

  test('music and effects toggle independently and persist', () async {
    await audio.setEffectsEnabled(false);
    expect(audio.effect('boom'), isFalse);
    await audio.startMusic();
    expect(backend.loop, GameAudio.musicAsset);

    await audio.setMusicEnabled(false);
    expect(backend.loop, isNull);
    expect(audio.isMusicPlaying, isFalse);

    final reloaded = GameAudio(backend: SilentAudioBackend());
    await reloaded.loadPreferences();
    expect(reloaded.musicEnabled, isFalse);
    expect(reloaded.effectsEnabled, isFalse);
  });

  test('disabled music does not start', () async {
    await audio.setMusicEnabled(false);
    await audio.startMusic();
    expect(backend.loop, isNull);
  });
}
