import 'package:flutter/material.dart';

import '../match/match_loadout_screen.dart';
import 'social_service.dart';

const List<String> avatarLabels = ['🏹', '🔥', '🌙', '⚡'];

/// Plan: username, profile picture, friends list, requests with
/// accept/decline, username search, opponent profile and room invites.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.social});

  final SocialService social;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _username = TextEditingController();
  final _search = TextEditingController();
  List<Friendship> _friends = const [];
  List<RoomInvite> _invites = const [];
  List<PlayerSummary> _results = const [];
  bool _loading = true;

  SocialService get _s => widget.social;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _username.dispose();
    _search.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      _toast(SocialService.describe(error));
    }
  }

  Future<void> _reload() => _guard(() async {
        final friends = await _s.friendships();
        final invites = await _s.invites();
        if (!mounted) return;
        setState(() {
          _friends = friends;
          _invites = invites;
          _loading = false;
        });
      }).whenComplete(() {
        if (mounted) setState(() => _loading = false);
      });

  Future<void> _saveUsername() => _guard(() async {
        final saved = await _s.setUsername(_username.text);
        _username.text = saved;
        _toast('تم حفظ اسم المستخدم: $saved');
      });

  Future<void> _runSearch() => _guard(() async {
        final results = await _s.search(_search.text);
        if (mounted) setState(() => _results = results);
        if (results.isEmpty) _toast('لا نتائج');
      });

  Future<void> _add(String username) => _guard(() async {
        final result = await _s.sendRequest(username);
        _toast(switch (result) {
          'accepted' => 'أصبحتما صديقين',
          'already_sent' => 'الطلب مرسل مسبقاً',
          _ => 'تم إرسال طلب الصداقة',
        });
        await _reload();
      });

  Future<void> _showProfile(PlayerSummary player) => _guard(() async {
        final stats = await _s.stats(player.userId);
        if (!mounted || stats == null) return;
        await showDialog<void>(
          context: context,
          builder: (context) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text(
                  '${avatarLabels[stats.player.avatarId % 4]} ${stats.player.username}'),
              content: Text(
                'المباريات: ${stats.matchesPlayed}\n'
                'الانتصارات: ${stats.wins}\n'
                'أعلى نقاط: ${stats.bestScore}',
                key: const ValueKey('profile-stats'),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق')),
              ],
            ),
          ),
        );
      });

  Widget _playerTile(PlayerSummary p, List<Widget> actions) => ListTile(
        key: ValueKey('player-${p.userId}'),
        leading: CircleAvatar(child: Text(avatarLabels[p.avatarId % 4])),
        title: Text(p.username),
        subtitle: p.displayName == null ? null : Text(p.displayName!),
        onTap: () => _showProfile(p),
        trailing: Wrap(spacing: 4, children: actions),
      );

  @override
  Widget build(BuildContext context) {
    final incoming =
        _friends.where((f) => f.relation == FriendRelation.incoming).toList();
    final outgoing =
        _friends.where((f) => f.relation == FriendRelation.outgoing).toList();
    final friends =
        _friends.where((f) => f.relation == FriendRelation.friend).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأصدقاء'),
          actions: [
            IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  const Text('ملفي',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('username-field'),
                          controller: _username,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(
                              labelText: 'اسم المستخدم (إنجليزي)'),
                        ),
                      ),
                      TextButton(
                          key: const ValueKey('username-save'),
                          onPressed: _saveUsername,
                          child: const Text('حفظ')),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      const Text('الصورة:'),
                      for (var i = 0; i < avatarLabels.length; i++)
                        ActionChip(
                          key: ValueKey('avatar-$i'),
                          label: Text(avatarLabels[i]),
                          onPressed: () => _guard(() async {
                            await _s.setAvatar(i);
                            _toast('تم تغيير الصورة');
                          }),
                        ),
                    ],
                  ),
                  if (_invites.isNotEmpty) ...[
                    const Divider(),
                    const Text('دعوات الغرف',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    for (final invite in _invites)
                      ListTile(
                        key: ValueKey('invite-${invite.id}'),
                        leading: const Icon(Icons.mail),
                        title: Text('${invite.fromUsername} يدعوك'),
                        subtitle: Text('الغرفة ${invite.roomCode}'),
                        trailing: Wrap(spacing: 4, children: [
                          FilledButton(
                            onPressed: () {
                              _s.dismissInvite(invite.id).ignore();
                              Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => MatchLoadoutScreen(
                                  initialServerUrl: invite.serverUrl,
                                  initialRoomCode: invite.roomCode,
                                  social: _s,
                                ),
                              ));
                            },
                            child: const Text('انضمام'),
                          ),
                          IconButton(
                            onPressed: () => _guard(() async {
                              await _s.dismissInvite(invite.id);
                              await _reload();
                            }),
                            icon: const Icon(Icons.close),
                          ),
                        ]),
                      ),
                  ],
                  const Divider(),
                  const Text('إضافة صديق',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('search-field'),
                          controller: _search,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(
                              labelText: 'ابحث باسم المستخدم'),
                          onSubmitted: (_) => _runSearch(),
                        ),
                      ),
                      IconButton(
                          key: const ValueKey('search-button'),
                          onPressed: _runSearch,
                          icon: const Icon(Icons.search)),
                    ],
                  ),
                  for (final p in _results)
                    _playerTile(p, [
                      TextButton(
                        key: ValueKey('add-${p.userId}'),
                        onPressed: () => _add(p.username),
                        child: const Text('إضافة'),
                      ),
                    ]),
                  if (incoming.isNotEmpty) ...[
                    const Divider(),
                    Text('طلبات واردة (${incoming.length})',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    for (final f in incoming)
                      _playerTile(f.player, [
                        TextButton(
                          key: ValueKey('accept-${f.player.userId}'),
                          onPressed: () => _guard(() async {
                            await _s.respond(f.player.userId, accept: true);
                            await _reload();
                          }),
                          child: const Text('قبول'),
                        ),
                        TextButton(
                          key: ValueKey('decline-${f.player.userId}'),
                          onPressed: () => _guard(() async {
                            await _s.respond(f.player.userId, accept: false);
                            await _reload();
                          }),
                          child: const Text('رفض'),
                        ),
                      ]),
                  ],
                  const Divider(),
                  Text('أصدقائي (${friends.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (friends.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('لا يوجد أصدقاء بعد'),
                    ),
                  for (final f in friends)
                    _playerTile(f.player, [
                      IconButton(
                        key: ValueKey('remove-${f.player.userId}'),
                        tooltip: 'إزالة',
                        onPressed: () => _guard(() async {
                          await _s.removeFriend(f.player.userId);
                          await _reload();
                        }),
                        icon: const Icon(Icons.person_remove),
                      ),
                    ]),
                  if (outgoing.isNotEmpty) ...[
                    const Divider(),
                    Text('طلبات مرسلة (${outgoing.length})',
                        style: const TextStyle(color: Colors.white70)),
                    for (final f in outgoing) _playerTile(f.player, const []),
                  ],
                ],
              ),
      ),
    );
  }
}
