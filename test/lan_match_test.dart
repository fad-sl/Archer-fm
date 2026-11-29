import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/game/network/lan_match.dart';
import 'package:archer_fm/game/network/match_combat_configuration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final config = decodeMatchCombatConfiguration(
    (jsonDecode(File('config/match-combat.example.json').readAsStringSync())
            as Map)
        .cast<String, dynamic>(),
  );

  test('beacon round-trips and rejects foreign packets', () {
    final packet = LanBeacon.encode(port: 8787, name: 'الرامي');
    expect(LanBeacon.decode(packet), (8787, 'الرامي'));
    expect(LanBeacon.decode(utf8.encode('{"app":"other","v":1,"port":1}')),
        isNull);
    expect(LanBeacon.decode(utf8.encode('not json')), isNull);
    expect(LanBeacon.decode(utf8.encode('{"app":"archer-fm","v":1,"port":0}')),
        isNull);
  });

  test('a phone can host a match that another device joins', () async {
    final host = LanMatchHost(port: 0 + 18787);
    await host.start(configuration: config);
    addTearDown(host.stop);
    expect(host.isRunning, isTrue);

    final socket = await WebSocket.connect('ws://127.0.0.1:${host.port}');
    addTearDown(socket.close);
    final first = socket.first.timeout(const Duration(seconds: 5));
    socket.add(jsonEncode({'type': 'create', 'durationMinutes': 10}));
    final welcome = jsonDecode(await first as String) as Map;
    expect(welcome['type'], 'welcome');
    expect(welcome['code'], isA<String>());
  });

  test('discovery hears the host beacon', () async {
    // Uses a private discovery port so parallel tests do not collide.
    const port = 41299;
    final listener = LanDiscovery.scan(
        timeout: const Duration(milliseconds: 1500), port: port);
    final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(sender.close);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      sender.send(LanBeacon.encode(port: 8787, name: 'host'),
          InternetAddress.loopbackIPv4, port);
    }
    final found = await listener;
    expect(found.single.port, 8787);
    expect(found.single.url, 'ws://127.0.0.1:8787');
  });
}
