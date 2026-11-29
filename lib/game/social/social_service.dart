import 'package:supabase_flutter/supabase_flutter.dart';

/// Calls one of the social SQL functions; swapped for a fake in tests.
typedef SocialRpc = Future<dynamic> Function(
    String function, Map<String, dynamic> params);

enum FriendRelation { friend, incoming, outgoing }

class PlayerSummary {
  const PlayerSummary({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarId = 0,
  });

  factory PlayerSummary.fromRow(Map row, {String idKey = 'user_id'}) =>
      PlayerSummary(
        userId: row[idKey] as String,
        username: (row['username'] as String?) ?? '—',
        displayName: row['display_name'] as String?,
        avatarId: (row['avatar_id'] as num?)?.toInt() ?? 0,
      );

  final String userId;
  final String username;
  final String? displayName;
  final int avatarId;
}

class Friendship {
  const Friendship(this.player, this.relation);
  final PlayerSummary player;
  final FriendRelation relation;
}

class PlayerStats {
  const PlayerStats({
    required this.player,
    required this.matchesPlayed,
    required this.wins,
    required this.bestScore,
  });
  final PlayerSummary player;
  final int matchesPlayed;
  final int wins;
  final int bestScore;
}

class RoomInvite {
  const RoomInvite({
    required this.id,
    required this.fromUsername,
    required this.serverUrl,
    required this.roomCode,
  });
  final int id;
  final String fromUsername;
  final String serverUrl;
  final String roomCode;
}

class MatchmakingStatus {
  const MatchmakingStatus({
    required this.inQueue,
    this.grouped = false,
    this.isHost = false,
    this.roomCode,
    this.serverUrl,
    this.waiting = 0,
  });
  final bool inQueue;
  final bool grouped;
  final bool isHost;
  final String? roomCode;
  final String? serverUrl;
  final int waiting;
}

/// Friends, invites, profiles and random matchmaking (see
/// supabase/migrations/202611290001_social_matchmaking.sql).
class SocialService {
  SocialService(this._rpc);

  factory SocialService.supabase(SupabaseClient client) =>
      SocialService((fn, params) => client.rpc(fn, params: params));

  final SocialRpc _rpc;

  static const Map<String, String> errorsAr = {
    'invalid_username': 'اسم المستخدم من 3 إلى 20 حرفاً إنجليزياً صغيراً أو رقماً أو _',
    'username_taken': 'اسم المستخدم مستخدم من لاعب آخر',
    'unknown_player': 'لا يوجد لاعب بهذا الاسم',
    'cannot_add_self': 'لا يمكنك إضافة نفسك',
    'no_pending_request': 'لم يعد الطلب موجوداً',
    'not_friends': 'يمكن دعوة الأصدقاء فقط',
    'not_group_host': 'المضيف فقط ينشئ الغرفة',
    'not_signed_in': 'سجّل الدخول أولاً',
  };

  /// Maps a server error to an Arabic message.
  static String describe(Object error) {
    final text = error is PostgrestException ? error.message : error.toString();
    for (final entry in errorsAr.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
    return 'تعذر الاتصال بالخادم، حاول مجدداً';
  }

  static List<Map> _rows(dynamic result) =>
      result is List ? result.cast<Map>() : const [];

  Future<String> setUsername(String username) async =>
      (await _rpc('set_username', {'p_username': username})) as String;

  Future<void> setAvatar(int avatarId) =>
      _rpc('set_avatar', {'p_avatar': avatarId});

  Future<List<PlayerSummary>> search(String query) async {
    if (query.trim().length < 2) return const [];
    return _rows(await _rpc('search_players', {'p_query': query}))
        .map(PlayerSummary.fromRow)
        .toList();
  }

  /// Returns 'sent', 'already_sent' or 'accepted'.
  Future<String> sendRequest(String username) async =>
      (await _rpc('send_friend_request', {'p_username': username})) as String;

  Future<void> respond(String requesterId, {required bool accept}) =>
      _rpc('respond_friend_request',
          {'p_requester': requesterId, 'p_accept': accept});

  Future<void> removeFriend(String otherId) =>
      _rpc('remove_friend', {'p_other': otherId});

  Future<List<Friendship>> friendships() async =>
      _rows(await _rpc('list_friendships', const {}))
          .map((row) => Friendship(
                PlayerSummary.fromRow(row, idKey: 'other_id'),
                FriendRelation.values.byName(row['relation'] as String),
              ))
          .toList();

  Future<PlayerStats?> stats(String userId) async {
    final rows = _rows(await _rpc('get_player_stats', {'p_user': userId}));
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PlayerStats(
      player: PlayerSummary.fromRow(row),
      matchesPlayed: (row['matches_played'] as num).toInt(),
      wins: (row['wins'] as num).toInt(),
      bestScore: (row['best_score'] as num).toInt(),
    );
  }

  Future<void> inviteFriend(String friendId,
          {required String serverUrl, required String roomCode}) =>
      _rpc('invite_friend', {
        'p_friend': friendId,
        'p_server_url': serverUrl,
        'p_room_code': roomCode,
      });

  Future<List<RoomInvite>> invites() async =>
      _rows(await _rpc('list_room_invites', const {}))
          .map((row) => RoomInvite(
                id: (row['id'] as num).toInt(),
                fromUsername: (row['from_username'] as String?) ?? '—',
                serverUrl: row['server_url'] as String,
                roomCode: row['room_code'] as String,
              ))
          .toList();

  Future<void> dismissInvite(int id) =>
      _rpc('dismiss_room_invite', {'p_id': id});

  Future<void> joinMatchmaking(
          {required int durationMinutes, required String serverUrl}) =>
      _rpc('join_matchmaking',
          {'p_duration': durationMinutes, 'p_server_url': serverUrl});

  Future<MatchmakingStatus> matchmakingStatus() async {
    final rows = _rows(await _rpc('matchmaking_status', const {}));
    if (rows.isEmpty) return const MatchmakingStatus(inQueue: false);
    final row = rows.first;
    return MatchmakingStatus(
      inQueue: true,
      grouped: row['group_id'] != null,
      isHost: row['is_host'] == true,
      roomCode: row['room_code'] as String?,
      serverUrl: row['server_url'] as String?,
      waiting: (row['waiting'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> publishRoom(String roomCode) =>
      _rpc('publish_matchmaking_room', {'p_room_code': roomCode});

  Future<void> leaveMatchmaking() => _rpc('leave_matchmaking', const {});
}
