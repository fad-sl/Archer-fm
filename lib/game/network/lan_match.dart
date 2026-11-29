import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'authoritative_match_session.dart';
import 'match_combat_authority.dart' show MatchCombatConfiguration;
import 'match_combat_configuration.dart';
import 'websocket_game_host.dart';

/// A match host found on the local network (Wi-Fi hotspot).
class LanHostInfo {
  const LanHostInfo({required this.address, required this.port, this.name});

  final String address;
  final int port;
  final String? name;

  String get url => 'ws://$address:$port';

  @override
  bool operator ==(Object other) =>
      other is LanHostInfo && other.address == address && other.port == port;

  @override
  int get hashCode => Object.hash(address, port);
}

/// Beacon format shared by host and discovery.
class LanBeacon {
  const LanBeacon._();

  static const int discoveryPort = 41235;
  static const String app = 'archer-fm';
  static const int version = 1;

  static List<int> encode({required int port, String? name}) => utf8.encode(
      jsonEncode({'app': app, 'v': version, 'port': port, 'name': name}));

  /// Returns the advertised game port, or null for foreign packets.
  static (int, String?)? decode(List<int> data) {
    try {
      final json = jsonDecode(utf8.decode(data));
      if (json is! Map || json['app'] != app || json['v'] != version) {
        return null;
      }
      final port = json['port'];
      if (port is! int || port <= 0 || port > 65535) return null;
      final name = json['name'];
      return (port, name is String ? name : null);
    } on Object {
      return null;
    }
  }
}

/// Runs the authoritative match server on this phone so up to three other
/// devices on the same hotspot can join without internet (plan: one device
/// hosts, the others connect to it).
class LanMatchHost {
  LanMatchHost(
      {this.port = 8787, this.beaconInterval = const Duration(seconds: 1)});

  static final LanMatchHost instance = LanMatchHost();

  static const String configAsset = 'config/match-combat.example.json';

  final int port;
  final Duration beaconInterval;

  WebSocketGameHost? _host;
  RawDatagramSocket? _beaconSocket;
  Timer? _beaconTimer;
  List<String> _addresses = const [];

  bool get isRunning => _host?.isRunning ?? false;
  List<String> get addresses => _addresses;

  /// URL other devices should use; the first private IPv4 address.
  String? get joinUrl =>
      _addresses.isEmpty ? null : 'ws://${_addresses.first}:$port';

  /// Local URL for the hosting phone itself.
  String get localUrl => 'ws://127.0.0.1:$port';

  static Future<List<String>> localAddresses() async {
    final result = <String>[];
    final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback) result.add(address.address);
      }
    }
    // Hotspot / home network ranges first.
    result.sort((a, b) => _rank(a).compareTo(_rank(b)));
    return result;
  }

  static int _rank(String ip) {
    if (ip.startsWith('192.168.')) return 0;
    if (ip.startsWith('172.')) return 1;
    if (ip.startsWith('10.')) return 2;
    return 3;
  }

  Future<void> start(
      {String? name, MatchCombatConfiguration? configuration}) async {
    if (kIsWeb) throw UnsupportedError('Hosting needs a phone, not a browser.');
    if (isRunning) return;
    final config = configuration ??
        decodeMatchCombatConfiguration(
          (jsonDecode(await rootBundle.loadString(configAsset)) as Map)
              .cast<String, dynamic>(),
        );
    final host = WebSocketGameHost(
      address: InternetAddress.anyIPv4,
      port: port,
      maxRooms: 4,
      sessionFactory: AuthoritativeMatchSession.configuredFactory(
        combatConfiguration: config,
      ),
    );
    await host.start();
    _host = host;
    _addresses = await localAddresses();
    await _startBeacon(name);
  }

  Future<void> _startBeacon(String? name) async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      _beaconSocket = socket;
      final packet = LanBeacon.encode(port: port, name: name);
      void send() {
        socket.send(packet, InternetAddress('255.255.255.255'),
            LanBeacon.discoveryPort);
      }

      send();
      _beaconTimer = Timer.periodic(beaconInterval, (_) => send());
    } catch (error) {
      // Joining by typed address still works without the beacon.
      debugPrint('LAN beacon unavailable: $error');
    }
  }

  Future<void> stop() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _beaconSocket?.close();
    _beaconSocket = null;
    final host = _host;
    _host = null;
    _addresses = const [];
    await host?.close();
  }
}

/// Listens for [LanMatchHost] beacons on the hotspot.
class LanDiscovery {
  static Future<List<LanHostInfo>> scan({
    Duration timeout = const Duration(seconds: 4),
    int port = LanBeacon.discoveryPort,
  }) async {
    if (kIsWeb) return const [];
    final found = <LanHostInfo>{};
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port,
          reuseAddress: true);
    } catch (error) {
      debugPrint('LAN discovery unavailable: $error');
      return const [];
    }
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final decoded = LanBeacon.decode(datagram.data);
      if (decoded == null) return;
      found.add(LanHostInfo(
          address: datagram.address.address,
          port: decoded.$1,
          name: decoded.$2));
    });
    await Future<void>.delayed(timeout);
    await sub.cancel();
    socket.close();
    return found.toList();
  }
}
