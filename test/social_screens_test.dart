import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/game/match/match_loadout_screen.dart';
import 'package:archer_fm/game/social/friends_screen.dart';
import 'package:archer_fm/game/social/matchmaking_screen.dart';
import 'package:archer_fm/game/social/social_service.dart';

/// In-memory stand-in for the Supabase functions.
class FakeSocialServer {
  final calls = <String>[];
  final friendships = <Map<String, dynamic>>[];
  final invites = <Map<String, dynamic>>[];
  Map<String, dynamic>? queueRow;
  int waiting = 1;

  Future<dynamic> call(String fn, Map<String, dynamic> p) async {
    calls.add(fn);
    switch (fn) {
      case 'set_username':
        final name = (p['p_username'] as String).trim().toLowerCase();
        if (name.length < 3) throw Exception('invalid_username');
        return name;
      case 'search_players':
        return [
          {'user_id': 'u2', 'username': 'rami', 'avatar_id': 1}
        ];
      case 'send_friend_request':
        friendships.add({
          'other_id': 'u2',
          'username': p['p_username'],
          'avatar_id': 1,
          'relation': 'outgoing',
        });
        return 'sent';
      case 'respond_friend_request':
        final row = friendships.firstWhere((f) => f['other_id'] == p['p_requester']);
        if (p['p_accept'] == true) {
          row['relation'] = 'friend';
        } else {
          friendships.remove(row);
        }
        return null;
      case 'list_friendships':
        return friendships;
      case 'list_room_invites':
        return invites;
      case 'get_player_stats':
        return [
          {
            'user_id': p['p_user'],
            'username': 'sara',
            'avatar_id': 2,
            'matches_played': 7,
            'wins': 3,
            'best_score': 900,
          }
        ];
      case 'join_matchmaking':
        queueRow = {
          'group_id': null,
          'is_host': false,
          'room_code': null,
          'server_url': p['p_server_url'],
        };
        return null;
      case 'matchmaking_status':
        return queueRow == null ? [] : [queueRow!..['waiting'] = waiting];
      case 'leave_matchmaking':
        queueRow = null;
        return null;
      default:
        return null;
    }
  }
}

void main() {
  late FakeSocialServer server;
  late SocialService social;

  setUp(() {
    server = FakeSocialServer();
    social = SocialService(server.call);
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  testWidgets('search a username and send a friend request', (tester) async {
    await pump(tester, FriendsScreen(social: social));
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'ra');
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-u2')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('send_friend_request'));
    expect(find.text('تم إرسال طلب الصداقة'), findsOneWidget);
    expect(find.textContaining('طلبات مرسلة (1)'), findsOneWidget);
  });

  testWidgets('accept an incoming request', (tester) async {
    server.friendships.add({
      'other_id': 'u3',
      'username': 'sara',
      'avatar_id': 2,
      'relation': 'incoming',
    });
    await pump(tester, FriendsScreen(social: social));
    expect(find.textContaining('طلبات واردة (1)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('accept-u3')));
    await tester.pumpAndSettle();
    expect(find.textContaining('أصدقائي (1)'), findsOneWidget);
  });

  testWidgets('tapping a player shows profile statistics', (tester) async {
    server.friendships.add({
      'other_id': 'u3',
      'username': 'sara',
      'avatar_id': 2,
      'relation': 'friend',
    });
    await pump(tester, FriendsScreen(social: social));
    await tester.tap(find.byKey(const ValueKey('player-u3')));
    await tester.pumpAndSettle();
    expect(find.textContaining('الانتصارات: 3'), findsOneWidget);
  });

  testWidgets('invalid username shows an Arabic error', (tester) async {
    await pump(tester, FriendsScreen(social: social));
    await tester.enterText(find.byKey(const ValueKey('username-field')), 'a');
    await tester.tap(find.byKey(const ValueKey('username-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('اسم المستخدم من 3'), findsOneWidget);
  });

  testWidgets('room invite opens the match screen prefilled', (tester) async {
    server.invites.add({
      'id': 5,
      'from_username': 'rami',
      'server_url': 'ws://192.168.43.1:8787',
      'room_code': 'ABC123',
    });
    await pump(tester, FriendsScreen(social: social));
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    final screen =
        tester.widget<MatchLoadoutScreen>(find.byType(MatchLoadoutScreen));
    expect(screen.initialRoomCode, 'ABC123');
    expect(screen.initialServerUrl, 'ws://192.168.43.1:8787');
  });

  testWidgets('matchmaking without a configured server explains why',
      (tester) async {
    await pump(tester, MatchmakingScreen(social: social, serverUrl: ''));
    expect(find.byKey(const ValueKey('matchmaking-no-server')), findsOneWidget);
    final start =
        tester.widget<FilledButton>(find.byKey(const ValueKey('mm-start')));
    expect(start.onPressed, isNull);
  });

  testWidgets('matchmaking waits, then a member joins the published room',
      (tester) async {
    await pump(
        tester,
        MatchmakingScreen(
            social: social,
            serverUrl: 'wss://play.example',
            pollInterval: const Duration(seconds: 1)));
    await tester.tap(find.byKey(const ValueKey('mm-duration-20')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mm-start')));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('1 من 4'), findsOneWidget);

    server.queueRow!
      ..['group_id'] = 'g1'
      ..['room_code'] = 'ROOM77';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final screen =
        tester.widget<MatchLoadoutScreen>(find.byType(MatchLoadoutScreen));
    expect(screen.initialRoomCode, 'ROOM77');
    expect(screen.initialDurationMinutes, 20);
    expect(server.calls, contains('leave_matchmaking'));
  });

  testWidgets('the group host creates the room', (tester) async {
    await pump(
        tester,
        MatchmakingScreen(
            social: social,
            serverUrl: 'wss://play.example',
            pollInterval: const Duration(seconds: 1)));
    await tester.tap(find.byKey(const ValueKey('mm-start')));
    await tester.pump();
    server.queueRow!
      ..['group_id'] = 'g1'
      ..['is_host'] = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final screen =
        tester.widget<MatchLoadoutScreen>(find.byType(MatchLoadoutScreen));
    expect(screen.initialRoomCode, isNull);
    expect(screen.onRoomCreated, isNotNull);
    screen.onRoomCreated!('NEW1');
    await tester.pump();
    expect(server.calls, contains('publish_matchmaking_room'));
  });
}
