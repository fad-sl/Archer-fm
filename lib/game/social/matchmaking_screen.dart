import 'dart:async';

import 'package:flutter/material.dart';

import '../match/match_loadout_screen.dart';
import 'social_service.dart';

/// Plan: random matchmaking between players who chose the same match
/// duration. The oldest of the four hosts the room; the others join it.
class MatchmakingScreen extends StatefulWidget {
  const MatchmakingScreen({
    super.key,
    required this.social,
    this.serverUrl = const String.fromEnvironment('GAME_SERVER_URL'),
    this.pollInterval = const Duration(seconds: 2),
  });

  final SocialService social;
  final String serverUrl;
  final Duration pollInterval;

  @override
  State<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends State<MatchmakingScreen> {
  int _minutes = 10;
  bool _searching = false;
  bool _opened = false;
  String? _status;
  Timer? _timer;

  SocialService get _s => widget.social;

  @override
  void dispose() {
    _timer?.cancel();
    if (_searching && !_opened) _s.leaveMatchmaking().ignore();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _s.joinMatchmaking(
          durationMinutes: _minutes, serverUrl: widget.serverUrl);
    } catch (error) {
      setState(() => _status = SocialService.describe(error));
      return;
    }
    setState(() {
      _searching = true;
      _opened = false;
      _status = 'جارٍ البحث عن لاعبين…';
    });
    _timer?.cancel();
    _timer = Timer.periodic(widget.pollInterval, (_) => _poll());
    await _poll();
  }

  Future<void> _cancel() async {
    _timer?.cancel();
    setState(() {
      _searching = false;
      _status = 'تم إلغاء البحث';
    });
    await _s.leaveMatchmaking().catchError((_) {});
  }

  Future<void> _poll() async {
    if (!_searching || _opened) return;
    MatchmakingStatus status;
    try {
      status = await _s.matchmakingStatus();
      if (!status.inQueue) {
        // Refresh after the row expired (e.g. app was in background).
        await _s.joinMatchmaking(
            durationMinutes: _minutes, serverUrl: widget.serverUrl);
        return;
      }
    } catch (error) {
      if (mounted) setState(() => _status = SocialService.describe(error));
      return;
    }
    if (!mounted) return;
    if (!status.grouped) {
      setState(() => _status =
          'في الانتظار: ${status.waiting} من 4 لاعبين لمباراة $_minutes دقيقة');
      return;
    }
    if (status.isHost) {
      _open(MatchLoadoutScreen(
        initialServerUrl: widget.serverUrl,
        initialDurationMinutes: _minutes,
        social: _s,
        onRoomCreated: (code) async {
          await _s.publishRoom(code).catchError((_) {});
          await _s.leaveMatchmaking().catchError((_) {});
        },
      ));
      setState(() => _status = 'وُجدت مباراة! أنشئ الغرفة الآن');
    } else if (status.roomCode != null) {
      await _s.leaveMatchmaking().catchError((_) {});
      _open(MatchLoadoutScreen(
        initialServerUrl: status.serverUrl ?? widget.serverUrl,
        initialRoomCode: status.roomCode,
        initialDurationMinutes: _minutes,
        social: _s,
      ));
      setState(() => _status = 'وُجدت مباراة! اضغط انضمام');
    } else {
      setState(() => _status = 'وُجدت مباراة، بانتظار المضيف لإنشاء الغرفة…');
    }
  }

  void _open(Widget page) {
    _opened = true;
    _timer?.cancel();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final configured = widget.serverUrl.startsWith('ws');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مطابقة عشوائية')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!configured)
              const Text(
                'خادم اللعب أونلاين غير مضبوط في هذه النسخة (GAME_SERVER_URL). '
                'استخدم اللعب المحلي عبر Hotspot أو التدريب ضد البوتات.',
                key: ValueKey('matchmaking-no-server'),
                style: TextStyle(color: Colors.orangeAccent),
              ),
            const Text('مدة المباراة'),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const [10, 20, 30, 45, 60])
                  ChoiceChip(
                    key: ValueKey('mm-duration-$m'),
                    selected: _minutes == m,
                    label: Text('$m دقيقة'),
                    onSelected:
                        _searching ? null : (_) => setState(() => _minutes = m),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (!_searching)
              FilledButton.icon(
                key: const ValueKey('mm-start'),
                onPressed: configured ? _start : null,
                icon: const Icon(Icons.search),
                label: const Text('ابحث عن مباراة'),
              )
            else
              OutlinedButton.icon(
                key: const ValueKey('mm-cancel'),
                onPressed: _cancel,
                icon: const Icon(Icons.close),
                label: const Text('إلغاء البحث'),
              ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Text(_status!, key: const ValueKey('mm-status')),
            ],
            if (_searching) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
