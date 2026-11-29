import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/game/network/authoritative_match_session.dart';
import 'package:archer_fm/game/network/match_combat_configuration.dart';
import 'package:archer_fm/game/network/websocket_game_host.dart';

/// Reads JSON messages from a socket one at a time.
class _Peer {
  _Peer(this.socket) {
    socket.listen((raw) => _inbox.add(jsonDecode(raw as String) as Map));
  }
  final WebSocket socket;
  final StreamController<Map> _inbox = StreamController<Map>();
  late final StreamIterator<Map> _it = StreamIterator(_inbox.stream);

  Future<Map> next(String type) async {
    while (await _it.moveNext().timeout(const Duration(seconds: 5))) {
      if (_it.current['type'] == type) return _it.current;
    }
    throw StateError('socket closed before $type');
  }

  void send(Map<String, Object?> m) => socket.add(jsonEncode(m));
}

void main() {
  late WebSocketGameHost host;

  setUp(() async {
    final config = decodeMatchCombatConfiguration(
      (jsonDecode(File('config/match-combat.example.json').readAsStringSync())
              as Map)
          .cast<String, dynamic>(),
    );
    host = WebSocketGameHost(
      address: InternetAddress.loopbackIPv4,
      port: 0,
      sessionFactory: AuthoritativeMatchSession.configuredFactory(
          combatConfiguration: config),
    );
    await host.start();
  });

  tearDown(() => host.close());

  Future<_Peer> connect() async =>
      _Peer(await WebSocket.connect(host.uri.toString()));

  test('only the room owner can remove a player before the match', () async {
    final owner = await connect();
    owner.send({'type': 'create', 'durationMinutes': 10});
    final created = await owner.next('welcome');
    final code = created['code'] as String;

    final guest = await connect();
    guest.send({'type': 'join', 'code': code});
    final joined = await guest.next('welcome');
    final guestId = joined['id'] as String;

    guest.send({'type': 'kick', 'playerId': created['id']});
    expect((await guest.next('kick_result'))['error'], 'not_room_owner');

    owner.send({'type': 'kick', 'playerId': guestId});
    expect((await owner.next('kick_result'))['error'], isNull);
    final notice = await guest.next('error');
    expect(notice['reason'], 'kicked');

    owner.send({'type': 'kick', 'playerId': guestId});
    expect((await owner.next('kick_result'))['error'], 'unknown_player');
  });
}
