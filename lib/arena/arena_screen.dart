import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../game/audio/game_audio.dart';
import '../game/controls/control_layout.dart';
import '../game/settings/graphics_quality.dart';
import '../game/inventory/chests_screen.dart';
import '../game/inventory/equipment.dart';
import '../game/inventory/inventory.dart';
import '../game/inventory/inventory_controller.dart';
import '../hero/hero3d.dart';
import '../hero/hero_assets.dart';
import '../monsters/monster3d.dart';
import '../monsters/monster_assets.dart';
import '../monsters/monster_models.dart';
import 'arena_bots.dart';
import 'arena_economy.dart';
import 'arena_minimap.dart';
import 'arena_camera.dart';
import 'arena_map.dart';
import 'arena_match.dart';

class ArenaScreen extends StatefulWidget {
  const ArenaScreen({
    super.key,
    this.loaderFactory,
    this.localHeroId = 'ranger',
    this.matchDuration = const Duration(minutes: 10),
    this.gearHealth = 0,
    this.gearAttack = 0,
    this.army,
    this.carryBonus = 0,
    this.monsterLevels = const {},
    this.heroLevel = 1,
    this.weaponId,
  });

  /// Equipped weapon id from the equipment page (null = starting weapon).
  final String? weaponId;

  /// Permanent hero level (fixed for the whole match).
  final int heroLevel;

  static const Map<MonsterType, String> monsterNamesAr = {
    MonsterType.blindStalker: 'المتسلل الأعمى',
    MonsterType.werewolf: 'المستذئب',
    MonsterType.stoneGolem: 'غولم الحجر',
    MonsterType.bogMonster: 'وحش المستنقع',
  };

  /// Free starting army (20 units in any split); null = default split.
  final Map<MonsterType, int>? army;

  /// Permanent carry-capacity and monster-level progression.
  final int carryBonus;
  final Map<MonsterType, int> monsterLevels;

  final HeroLoaderFactory? loaderFactory;

  /// Hero chosen before the match; kept for the whole match.
  final String localHeroId;
  final Duration matchDuration;

  /// Bonuses from the local hero's equipped gear.
  final int gearHealth;
  final int gearAttack;

  @override
  State<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends State<ArenaScreen>
    with SingleTickerProviderStateMixin {
  ArenaMap? _map;
  ArenaMatch? _match;
  ArenaCamera _camera = ArenaCamera();
  ui.Picture? _terrain;
  ui.Picture? _fogPicture;
  ui.Picture? _minimapTerrain;
  int _fogRevision = -1;

  final Map<String, Hero3D> _heroes = {};
  final Map<String, Monster3D> _monsters = {};
  final Map<String, (double, double)> _lastMonsterPositions = {};
  ArenaBots? _bots;
  final Map<String, (double, double)> _lastHeroPositions = {};
  final Map<String, double> _monsterDeathTimers = {};

  Ticker? _ticker;
  Duration _lastTick = Duration.zero;

  Offset _stick = Offset.zero;
  Offset _stickOrigin = Offset.zero;
  bool _stickActive = false;
  double _attackCooldown = 0;

  String? _error;
  bool _loading = true;

  final List<String> _log = [];

  // Crystal-destroyed notifications (plan: notify every player).
  final Map<String, int> _crystalCounts = {};
  String? _toast;
  double _toastTimer = 0;
  int _lastLocalHealth = -1;
  bool _wasOver = false;
  bool _shopOpen = false;
  final AdaptiveQuality _quality = AdaptiveQuality();
  MatchReward? _reward;
  bool _rewardGranted = false;

  /// Credits permanent currency once per match (kept even on a loss).
  Future<void> _grantReward({required bool won}) async {
    final match = _match;
    if (match == null || _rewardGranted) return;
    _rewardGranted = true;
    final score = match.scoreOf(match.localHero.ownerId);
    try {
      final hero = match.localHero;
      final reward = await InventoryController.instance.mutate((inv) =>
          inv.grantMatchReward(
              score: score,
              won: won,
              heroId: hero.heroId,
              heroXpEarned: hero.xp,
              chestsFound: match.chestsCollected[hero.ownerId] ?? 0));
      if (mounted) setState(() => _reward = reward);
    } catch (error) {
      debugPrint('Match reward failed: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final map = await ArenaMap.load();
      final match = ArenaMatch(
        map: map,
        localHeroId: widget.localHeroId,
        matchDuration: widget.matchDuration,
        localGearHealth: widget.gearHealth,
        localGearAttack: widget.gearAttack,
        localArmy: widget.army,
        localCarryBonus: widget.carryBonus,
        localMonsterLevels: widget.monsterLevels,
        localHeroLevel: widget.heroLevel,
        localWeaponId: widget.weaponId,
      );
      _bots = ArenaBots(match);
      _camera.targetX = match.localHero.x;
      _camera.targetY = match.localHero.y;
      final terrain = _buildTerrain(map);
      _minimapTerrain = ArenaMinimap.buildTerrain(map);
      for (var i = 0; i < match.heroes.length; i++) {
        final state = match.heroes[i];
        final hero = Hero3D(state.heroId, height: 90);
        hero.onSound = identical(state, match.localHero)
            ? (sound) => GameAudio.instance.effect(sound)
            : (_) {};
        hero.onStrike = (step) => match.attackWithHero(state, step: step);
        hero.load().then((_) {
          if (mounted) setState(() {});
        }).catchError((_) {});
        _heroes[state.id] = hero;
      }
      if (!mounted) return;
      setState(() {
        _map = map;
        _match = match;
        _terrain = terrain;
        _loading = false;
      });
      for (final p in map.players) {
        _crystalCounts[p.id] = match.aliveCrystalsCount(p.id);
      }
      _lastLocalHealth = match.localHero.health;
      GameAudio.instance.startMusic();
      _ticker = createTicker(_onTick)..start();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    GameAudio.instance.stopMusic();
    _ticker?.dispose();
    for (final hero in _heroes.values) {
      hero.dispose();
    }
    for (final monster in _monsters.values) {
      monster.dispose();
    }
    _match?.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    _quality.addFrame((elapsed - _lastTick).inMicroseconds / 1e6);
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6)
        .clamp(0.0, 0.05)
        .toDouble();
    _lastTick = elapsed;
    final match = _match;
    if (match == null) return;

    if (_stickActive) {
      match.moveHeroBy(match.localHero, _stick.dx, _stick.dy,
          Duration(microseconds: (dt * 1e6).round()));
    }
    _attackCooldown = math.max(0, _attackCooldown - dt);

    _bots?.update(dt);
    match.update(Duration(microseconds: (dt * 1e6).round()));
    _updateFeedback(match, dt);
    if (match.fog.revision != _fogRevision) {
      _fogRevision = match.fog.revision;
      _fogPicture = _buildFog(match);
    }

    // Hero visual state.
    for (final state in match.heroes) {
      final hero = _heroes[state.id];
      if (hero == null || !hero.isReady) continue;
      if (!state.isAlive) {
        if (!hero.isDead) hero.hurt(hero.hp > 0 ? hero.hp : 100);
      } else if (hero.isDead) {
        hero.revive(state.health);
      } else {
        hero.hp = state.health;
      }
      final prev = _lastHeroPositions[state.id];
      final moving = state.isAlive &&
          prev != null &&
          ((state.x - prev.$1).abs() + (state.y - prev.$2).abs()) > 0.002;
      _lastHeroPositions[state.id] = (state.x, state.y);
      hero.maxCombo = 5;
      hero.update(
          dt, moving ? Offset(state.facingX, state.facingY) : Offset.zero);
    }

    // Monster views.
    final attackingIds = match.attackingMonsterIds;
    for (final unit in match.liveMonsters) {
      final view = _ensureMonster(unit);
      if (view == null) continue;
      if (view.isReady) {
        view.hp = unit.health;
        final previous = _lastMonsterPositions[unit.id];
        var moving = false;
        Offset direction = Offset.zero;
        if (previous != null) {
          final dx = unit.positionX - previous.$1;
          final dy = unit.positionY - previous.$2;
          if (dx * dx + dy * dy > 0.0001) {
            moving = true;
            final length = math.sqrt(dx * dx + dy * dy);
            direction = Offset(dx / length, dy / length);
          }
        }
        _lastMonsterPositions[unit.id] = (unit.positionX, unit.positionY);
        view.update(
          dt,
          moveDir: moving ? direction : null,
          attacking: attackingIds.contains(unit.id),
        );
      }
    }

    // Dying monsters.
    for (final unit in match.dyingMonsters) {
      final view = _monsters[unit.id] ?? _ensureMonster(unit);
      if (view == null) continue;
      if (!_monsterDeathTimers.containsKey(unit.id)) {
        _monsterDeathTimers[unit.id] = 2.3;
        GameAudio.instance.effect('hit', volume: 0.5);
        if (view.isReady && !view.isDead) view.takeHit(view.hp + 1);
      }
      if (view.isReady) view.update(dt);
      final remaining = (_monsterDeathTimers[unit.id] ?? 0) - dt;
      _monsterDeathTimers[unit.id] = remaining;
      if (remaining <= 0) {
        match.runtime.completeDeathAnimation(unit.id);
        _monsterDeathTimers.remove(unit.id);
        _monsters.remove(unit.id)?.dispose();
        _lastMonsterPositions.remove(unit.id);
      }
    }

    // Camera follow.
    final heroState = match.localHero;
    _camera.targetX += (heroState.x - _camera.targetX) * 0.12;
    _camera.targetY += (heroState.y - _camera.targetY) * 0.12;

    // Log tail from match.
    if (match.events.isNotEmpty &&
        (_log.isEmpty || _log.first != match.events.first)) {
      _log.insert(0, match.events.first);
      if (_log.length > 8) _log.removeRange(8, _log.length);
    }

    if (mounted) setState(() {});
  }

  Monster3D? _ensureMonster(MonsterUnit unit) {
    var view = _monsters[unit.id];
    if (view != null) return view;
    final asset = MonsterAssetCatalog.forType3D(unit.type);
    view = Monster3D(asset.id, height: asset.heightScale);
    view.isStealth = asset.role == 'stealth';
    view.isHeavyAoe = asset.role == 'heavy';
    final ownerId = unit.ownerId;
    view.onHit = (center, radius, damage) {
      final match = _match;
      if (match == null) return;
      final world = _camera.screenToWorld(center, context.size ?? Size.zero);
      final meters = radius / _camera.zoom;
      for (final other in match.liveMonsters) {
        if (other.ownerId == ownerId || !other.isAlive) continue;
        final dx = other.positionX - world.$1;
        final dy = other.positionY - world.$2;
        if (dx * dx + dy * dy <= (meters * 1.2) * (meters * 1.2)) {
          other.applyDamage(damage);
        }
      }
      for (final hero in match.heroes) {
        if (hero.ownerId == ownerId || !hero.isAlive) continue;
        final dx = hero.x - world.$1;
        final dy = hero.y - world.$2;
        if (dx * dx + dy * dy <= (meters * 1.2) * (meters * 1.2)) {
          hero.applyDamage(damage);
        }
      }
    };
    view.load().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
    _monsters[unit.id] = view;
    return view;
  }

  void _attack() {
    final match = _match;
    if (match == null) return;
    final state = match.localHero;
    final view = _heroes[state.id];
    if (view == null || !view.isReady || !state.isAlive) return;
    view.face(Offset(state.facingX, state.facingY));
    view.attack();
  }

  void _ultimate(int slot) {
    final match = _match;
    if (match == null) return;
    final state = match.localHero;
    final view = _heroes[state.id];
    if (view == null || !view.isReady || !view.canAct) return;
    if (match.ultimateWithHero(state, slot)) {
      view.face(Offset(state.facingX, state.facingY));
      view.ultimate(slot);
    }
  }

  String _ultLabel(ArenaHeroState hero, int slot) {
    final need = ArenaMatch.ultUnlockLevels[slot - 1];
    if (hero.level < need) return 'L$need';
    final cd = hero.ultCooldowns[slot - 1];
    if (cd > 0) return '${cd.ceil()}';
    final cost = _match?.ultimateEnergyCost(slot) ?? 0;
    if (hero.energy < cost) return '⚡${cost.round()}';
    return '$slot';
  }

  void _handleMapTap(Offset localPosition, Size size) {
    final match = _match;
    if (match == null) return;
    final world = _camera.screenToWorld(localPosition, size);
    match.moveHeroTo(match.localHero, world.$1, world.$2);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0B1310),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _map == null || _match == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0B1310),
        body: Center(
          child: Text(_error ?? 'تعذر تحميل الخريطة',
              style: const TextStyle(color: Colors.white)),
        ),
      );
    }

    final map = _map!;
    final match = _match!;
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1310),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(builder: (context, constraints) {
                final viewport =
                    Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) =>
                      _handleMapTap(details.localPosition, viewport),
                  child: CustomPaint(
                    painter: _ArenaPainter(
                      map: map,
                      match: match,
                      camera: _camera,
                      terrain: _terrain,
                      fog: _fogPicture,
                      lowQuality: _quality.isLow,
                      heroes: _heroes,
                      monsters: _monsters,
                      viewport: viewport,
                    ),
                    size: viewport,
                  ),
                );
              }),
            ),
            _buildHud(map, match, size),
            _buildControls(match, size),
            _buildShop(match),
            if (_minimapTerrain != null)
              Positioned(
                top: 50,
                left: 8,
                child: ArenaMinimap(
                  match: match,
                  terrain: _minimapTerrain!,
                  onTapWorld: (x, y) => match.moveHeroTo(match.localHero, x, y),
                ),
              ),
            if (_toast != null)
              Positioned(
                top: 52,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    key: const ValueKey('arena-toast'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xCC7A1F1F),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_toast!,
                        style: const TextStyle(color: Colors.white)),
                  ),
                ),
              ),
            if (match.isOver) _buildResult(match),
          ],
        ),
      ),
    );
  }

  void _updateFeedback(ArenaMatch match, double dt) {
    for (final p in match.map.players) {
      final now = match.aliveCrystalsCount(p.id);
      final before = _crystalCounts[p.id] ?? now;
      if (now < before) {
        final mine = p.id == match.localHero.ownerId;
        _toast = mine
            ? 'تحطمت إحدى بلوراتك! (بقي $now)'
            : 'تحطمت بلورة للاعب ${p.id} (بقي $now)';
        _toastTimer = 3;
        GameAudio.instance.effect('boom');
      }
      _crystalCounts[p.id] = now;
    }
    if (_toastTimer > 0) {
      _toastTimer -= dt;
      if (_toastTimer <= 0) _toast = null;
    }
    final local = match.localHero;
    if (_lastLocalHealth >= 0 && local.health < _lastLocalHealth) {
      GameAudio.instance.effect(local.isAlive ? 'hurt' : 'death', volume: 0.7);
    }
    _lastLocalHealth = local.health;
    if (match.isOver && !_wasOver) {
      _wasOver = true;
      GameAudio.instance.stopMusic();
      _grantReward(won: match.winnerId == match.localHero.ownerId);
    }
  }

  void _shopAction(bool ok, String done) {
    setState(() {
      _toast = ok ? done : 'الموارد غير كافية';
      _toastTimer = 2;
    });
  }

  Widget _buildShop(ArenaMatch match) {
    final me = match.localHero.ownerId;
    final army = match.playerArmies[me]!;
    Widget button(String label, VoidCallback? onTap, {Key? key}) => Padding(
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: 172,
            child: FilledButton.tonal(
              key: key,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: onTap,
              child: Text(label,
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis),
            ),
          ),
        );
    return Positioned(
      top: 50,
      left: 0,
      right: 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            key: const ValueKey('arena-shop'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => setState(() => _shopOpen = !_shopOpen),
            icon: const Icon(Icons.storefront, size: 18),
            label: Text('الجيش ${army.aliveCount}'),
          ),
          if (_shopOpen) ...[
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final type in MonsterType.values)
                    button(
                      'شراء ${ArenaScreen.monsterNamesAr[type]} · ${match.monsterPrice(type)}',
                      () => _shopAction(match.buyMonster(me, type),
                          'انضم ${ArenaScreen.monsterNamesAr[type]} إلى جيشك'),
                      key: ValueKey('buy-${type.name}'),
                    ),
                  button(
                    'سعة الحمل +${ArenaBalance.carryUpgradeStep} · ${match.carryUpgradeCost(me)}',
                    () => _shopAction(
                        match.upgradeCarryCapacity(me), 'زادت سعة الحمل'),
                    key: const ValueKey('upgrade-carry'),
                  ),
                  button(
                    'إعادة بناء بلورة · ${match.rebuildCost(me)}',
                    match.aliveCrystalsCount(me) >= ArenaBalance.maxCrystals
                        ? null
                        : () => _shopAction(match.rebuildCrystal(me) != null,
                            'تم بناء بلورة جديدة'),
                    key: const ValueKey('rebuild-crystal'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatTime(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  Future<void> _confirmExit() async {
    final match = _match;
    if (match == null || match.isOver) {
      Navigator.of(context).maybePop();
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الخروج من المباراة؟'),
          content: const Text('الخروج من مباراة جارية يُحسب خسارة.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('متابعة اللعب'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('خروج'),
            ),
          ],
        ),
      ),
    );
    if (leave == true && mounted) {
      // Leaving an active match counts as a loss; earned coins are kept.
      await _grantReward(won: false);
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Widget _buildResult(ArenaMatch match) {
    final local = match.localHero.ownerId;
    final won = match.winnerId == local;
    final standings = match.standings;
    return Positioned.fill(
      child: Container(
        color: Colors.black87,
        alignment: Alignment.center,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                won ? 'فزت!' : 'خسرت',
                key: const ValueKey('arena-result-title'),
                style: TextStyle(
                  color: won ? const Color(0xFFFFC857) : Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text('الفائز: ${match.winnerId}',
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 12),
              for (var i = 0; i < standings.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${i + 1}. ${standings[i]}${standings[i] == local ? ' (أنت)' : ''}'
                    ' · ${match.scoreOf(standings[i])} نقطة'
                    ' · ${match.aliveCrystalsCount(standings[i])} بلورات',
                    style: TextStyle(
                      color: standings[i] == local
                          ? const Color(0xFF9CCFB0)
                          : Colors.white,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (_reward != null) ...[
                if (_reward!.heroXp > 0)
                  Text(
                      '+${_reward!.heroXp} خبرة للبطل${_reward!.levelUp ? ' · ارتفع المستوى!' : ''}',
                      style: const TextStyle(color: Color(0xFF9CCFB0))),
                Text(
                    [
                      for (final e in _reward!.materials.entries)
                        '+${e.value} ${e.key.nameAr}',
                    ].join(' · '),
                    style: const TextStyle(color: Colors.white70)),
                Text('+${_reward!.coins} 🪙 عملة دائمة',
                    key: const ValueKey('arena-reward-coins'),
                    style: const TextStyle(
                        color: Color(0xFFFFC857), fontWeight: FontWeight.w700)),
                if (_reward!.chest != null) ...[
                  const SizedBox(height: 4),
                  const Text('محتوى الصناديق:',
                      style: TextStyle(color: Colors.white)),
                  ChestRewardList(reward: _reward!.chest!),
                ],
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('arena-result-exit'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('العودة للقائمة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHud(ArenaMap map, ArenaMatch match, Size size) {
    final hero = match.localHero;
    final crystals = match.aliveCrystalsCount(hero.ownerId);
    return Positioned(
      top: 8,
      left: 8,
      right: 8,
      child: Row(
        children: [
          Flexible(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                '⏱ ${_formatTime(match.remainingTime)} · نقاط: ${match.scoreOf(hero.ownerId)} · موارد: ${match.resourcesOf(hero.ownerId)}/${match.capacityOf(hero.ownerId)} · بلورات: $crystals/7 · HP: ${hero.health}/${hero.maxHealth} · طاقة ${hero.energy.floor()} · لفل ${hero.level}${hero.isProtected ? ' · محمي' : ''}',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(10)),
              child: Text(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                '${match.localHero.weaponNameAr} · ${_log.isEmpty ? 'جاهز' : _log.first}',
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              key: const ValueKey('arena-exit'),
              tooltip: 'خروج',
              onPressed: _confirmExit,
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls(ArenaMatch match, Size size) {
    final scale = ControlLayout.scale;
    final joystick = Transform.scale(
      scale: scale,
      alignment: ControlLayout.swapSides
          ? Alignment.bottomRight
          : Alignment.bottomLeft,
      child: _buildJoystick(),
    );
    final actions = Transform.scale(
      scale: scale,
      alignment: ControlLayout.swapSides
          ? Alignment.bottomLeft
          : Alignment.bottomRight,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'تصغير',
                onPressed: () {
                  _camera.zoom -= 2;
                  _camera.clampZoom();
                },
                icon: const Icon(Icons.remove, color: Colors.white),
              ),
              IconButton(
                tooltip: 'تكبير',
                onPressed: () {
                  _camera.zoom += 2;
                  _camera.clampZoom();
                },
                icon: const Icon(Icons.add, color: Colors.white),
              ),
            ],
          ),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var slot = 1; slot <= 4; slot++)
                  SizedBox(
                    width: 56,
                    child: Tooltip(
                      message: ArenaMatch.abilityNamesAr[match.localHero.heroId]
                              ?[slot - 1] ??
                          'القدرة $slot',
                      child: ElevatedButton(
                        key: ValueKey('arena-ult-$slot'),
                        onPressed: () => _ultimate(slot),
                        style: ElevatedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: const Color(0xFF6A3AB2),
                          foregroundColor: Colors.white,
                        ),
                        child: Text(_ultLabel(match.localHero, slot)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 96,
            height: 96,
            child: ElevatedButton(
              key: const ValueKey('arena-attack'),
              onPressed: _attack,
              style: ElevatedButton.styleFrom(
                shape: const CircleBorder(),
                backgroundColor: const Color(0xFFB23A3A),
                foregroundColor: Colors.white,
                textStyle:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              child: const Text('هجوم'),
            ),
          ),
        ],
      ),
    );
    // Laid out left-to-right on purpose: movement on the left and actions on
    // the right regardless of the Arabic UI direction (plan), unless swapped.
    return Positioned(
      bottom: ControlLayout.bottomOffset,
      left: ControlLayout.sideOffset,
      right: ControlLayout.sideOffset,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: ControlLayout.swapSides
              ? [actions, const Spacer(), joystick]
              : [joystick, const Spacer(), actions],
        ),
      ),
    );
  }

  Widget _buildJoystick() {
    return GestureDetector(
      onPanStart: (details) {
        _stickOrigin = details.localPosition;
        _stickActive = true;
      },
      onPanUpdate: (details) {
        final delta = details.localPosition - _stickOrigin;
        final length = delta.distance;
        if (length > 42) {
          _stick = delta / length * 42;
        } else {
          _stick = delta;
        }
      },
      onPanEnd: (_) {
        _stick = Offset.zero;
        _stickActive = false;
      },
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white38),
        ),
        child: Center(
          child: Transform.translate(
            offset: _stick,
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Colors.white54,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }

  ui.Picture _buildFog(ArenaMatch match) {
    final fog = match.fog;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..color = const Color(0xF0050807);
    final half = fog.cellSize / 2;
    for (var row = 0; row < fog.columns; row++) {
      for (var col = 0; col < fog.columns; col++) {
        if (fog.isRevealedCell(col, row)) continue;
        final c = fog.cellCenter(col, row);
        // Slightly oversized so neighbouring cells overlap without seams.
        final e = half + 0.05;
        final p0 = ArenaCamera.project(c.$1 - e, c.$2 - e, 0);
        final p1 = ArenaCamera.project(c.$1 + e, c.$2 - e, 0);
        final p2 = ArenaCamera.project(c.$1 + e, c.$2 + e, 0);
        final p3 = ArenaCamera.project(c.$1 - e, c.$2 + e, 0);
        canvas.drawPath(
            ui.Path()
              ..moveTo(p0.dx, p0.dy)
              ..lineTo(p1.dx, p1.dy)
              ..lineTo(p2.dx, p2.dy)
              ..lineTo(p3.dx, p3.dy)
              ..close(),
            paint);
      }
    }
    return recorder.endRecording();
  }

  ui.Picture _buildTerrain(ArenaMap map) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var row = 0; row < ArenaMap.size; row++) {
      for (var col = 0; col < ArenaMap.size; col++) {
        final cell = ArenaCell(col, row);
        final z = map.charAt(col, row) == '~' ? -0.8 : map.heightAtCell(cell);
        final char = map.charAt(col, row);
        Color color;
        switch (char) {
          case '=':
            color = const Color(0xFFC9A86A);
            break;
          case 'B':
          case 'b':
            color = const Color(0xFF8B5A2B);
            break;
          case '.':
            final c = map.cellCenter(cell);
            final ground = map.biomeAt(c.$1, c.$2).ground;
            color = Color.lerp(
              Color(ground.$1),
              Color(ground.$2),
              (z / 1.5).clamp(0.0, 1.0),
            )!;
            break;
          case ':':
            color = const Color(0xFF6D6255);
            break;
          case '~':
            color = const Color(0xFF2F6D8E);
            break;
          case '#':
            color = const Color(0xFF7A6A55);
            break;
          case 'R':
            color = const Color(0xFF5A534A);
            break;
          case 'C':
            color = const Color(0xFF4A3F55);
            break;
          case 'T':
            color = const Color(0xFF55606A);
            break;
          case 'K':
            color = const Color(0xFF5A3F6A);
            break;
          default:
            color = const Color(0xFF334033);
        }
        final bl = map.cellCorner(col, row);
        final br = map.cellCorner(col, row, right: true);
        final tr = map.cellCorner(col, row, right: true, top: true);
        final tl = map.cellCorner(col, row, top: true);
        final p0 = ArenaCamera.project(bl.$1, bl.$2, z);
        final p1 = ArenaCamera.project(br.$1, br.$2, z);
        final p2 = ArenaCamera.project(tr.$1, tr.$2, z);
        final p3 = ArenaCamera.project(tl.$1, tl.$2, z);
        final path = ui.Path()
          ..moveTo(p0.dx, p0.dy)
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(p2.dx, p2.dy)
          ..lineTo(p3.dx, p3.dy)
          ..close();
        canvas.drawPath(path, Paint()..color = color);
      }
    }
    // faint grid
    final gridPaint = Paint()
      ..color = const Color(0x22000000)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;
    for (var i = 0; i <= ArenaMap.size; i++) {
      final a = ArenaCamera.project(-48 + i.toDouble(), -48, 0);
      final b = ArenaCamera.project(-48 + i.toDouble(), 48, 0);
      canvas.drawLine(a, b, gridPaint);
      final c = ArenaCamera.project(-48, -48 + i.toDouble(), 0);
      final d = ArenaCamera.project(48, -48 + i.toDouble(), 0);
      canvas.drawLine(c, d, gridPaint);
    }
    return recorder.endRecording();
  }
}

class _ArenaPainter extends CustomPainter {
  _ArenaPainter({
    required this.map,
    required this.match,
    required this.camera,
    required this.terrain,
    this.fog,
    this.lowQuality = false,
    required this.heroes,
    required this.monsters,
    required this.viewport,
  });

  final ArenaMap map;
  final ArenaMatch match;
  final ArenaCamera camera;
  final ui.Picture? terrain;
  final ui.Picture? fog;

  /// Low quality draws monsters as simple markers (weaker phones).
  final bool lowQuality;
  final Map<String, Hero3D> heroes;
  final Map<String, Monster3D> monsters;
  final Size viewport;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final target = ArenaCamera.project(camera.targetX, camera.targetY, 0);
    canvas.translate(
        size.width / 2 - target.dx * (camera.zoom / ArenaCamera.baseScale),
        size.height / 2 - target.dy * (camera.zoom / ArenaCamera.baseScale));
    canvas.scale(camera.zoom / ArenaCamera.baseScale);
    if (terrain != null) canvas.drawPicture(terrain!);
    canvas.restore();

    // Depth-sorted dynamic objects.
    final drawables = <_Drawable>[];

    // Obstacles.
    for (final wall in map.walls) {
      drawables.add(_Drawable(
        camera.worldToScreen(wall.rect.centerX, wall.rect.centerY, 0, size).dy,
        (canvas) => _drawPrism(
            canvas, camera, size, wall.rect, 1.8, const Color(0xFF8A7A62)),
      ));
    }
    for (final rock in map.rocks) {
      drawables.add(_Drawable(
        camera.worldToScreen(rock.rect.centerX, rock.rect.centerY, 0, size).dy,
        (canvas) => _drawPrism(
            canvas, camera, size, rock.rect, 1.0, const Color(0xFF5A534A)),
      ));
    }
    for (final tower in map.towers) {
      drawables.add(_Drawable(
        camera
            .worldToScreen(tower.rect.centerX, tower.rect.centerY, 0, size)
            .dy,
        (canvas) => _drawPrism(
            canvas, camera, size, tower.rect, 5.0, const Color(0xFF6A7A8A)),
      ));
    }
    for (final player in map.players) {
      final destroyed = match.isCastleDestroyed(player.id);
      drawables.add(_Drawable(
        camera
            .worldToScreen(
                player.castle.centerX, player.castle.centerY, 0, size)
            .dy,
        (canvas) {
          _drawPrism(
            canvas,
            camera,
            size,
            player.castle,
            destroyed ? 1.0 : 6.0,
            destroyed ? const Color(0xFF444444) : Color(player.colorValue),
          );
          if (destroyed) return;
          final top = camera.worldToScreen(
              player.castle.centerX, player.castle.centerY, 6.6, size);
          const barWidth = 60.0;
          final fraction =
              (match.aliveCrystalsCount(player.id) / 7).clamp(0.0, 1.0);
          canvas.drawRect(
              Rect.fromLTWH(top.dx - barWidth / 2, top.dy - 8, barWidth, 6),
              Paint()..color = Colors.black54);
          canvas.drawRect(
              Rect.fromLTWH(
                  top.dx - barWidth / 2, top.dy - 8, barWidth * fraction, 6),
              Paint()..color = Color(player.colorValue));
        },
      ));
    }
    for (final crystal in map.crystals) {
      if (!crystal.isAlive) continue;
      final color = Color(
          map.players.firstWhere((p) => p.id == crystal.ownerId).colorValue);
      drawables.add(_Drawable(
        camera.worldToScreen(crystal.x, crystal.y, 0, size).dy,
        (canvas) {
          final center = camera.worldToScreen(crystal.x, crystal.y, 3.0, size);
          final ground = camera.worldToScreen(crystal.x, crystal.y, 0, size);
          final paint = Paint()..color = color;
          final path = ui.Path()
            ..moveTo(center.dx, center.dy - 18)
            ..lineTo(center.dx + 12, center.dy)
            ..lineTo(center.dx, center.dy + 12)
            ..lineTo(center.dx - 12, center.dy)
            ..close();
          canvas.drawPath(path, paint);
          // health bar
          final barWidth = 26.0;
          final left = ground.dx - barWidth / 2;
          final top = ground.dy - 30;
          canvas.drawRect(Rect.fromLTWH(left, top, barWidth, 4),
              Paint()..color = Colors.black54);
          canvas.drawRect(
              Rect.fromLTWH(left, top, barWidth * crystal.healthFraction, 4),
              Paint()..color = Colors.greenAccent);
        },
      ));
    }
    for (final camp in map.camps) {
      final state = match.camps.firstWhere((c) => c.camp.id == camp.id,
          orElse: () => match.camps.first);
      final color = _campColor(camp.type);
      drawables.add(_Drawable(
        camera.worldToScreen(camp.x, camp.y, 0, size).dy,
        (canvas) {
          final center = camera.worldToScreen(camp.x, camp.y, 0.5, size);
          canvas.drawCircle(center, 6, Paint()..color = color);
          if (state.aliveCount == 0) {
            final text = TextPainter(
              text: TextSpan(
                text: state.timer.toStringAsFixed(0),
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            text.paint(
                canvas, Offset(center.dx - text.width / 2, center.dy - 18));
          }
        },
      ));
    }
    for (final chest in match.mapChests) {
      final c = camera.worldToScreen(chest.x, chest.y, 0, size);
      canvas.drawRect(Rect.fromCenter(center: c, width: 14, height: 10),
          Paint()..color = const Color(0xFF8B5A2B));
      canvas.drawRect(
          Rect.fromCenter(center: c.translate(0, -3), width: 14, height: 3),
          Paint()..color = const Color(0xFFFFC857));
    }
    final ownerColors = {
      for (final p in map.players) p.id: Color(p.colorValue),
    };
    final scale = camera.zoom / ArenaCamera.baseScale;
    for (final mine in match.mines) {
      final center = camera.worldToScreen(mine.x, mine.y, 0, size);
      final radius = mine.radius * scale;
      final color = ownerColors[mine.ownerId] ?? Colors.white;
      canvas.drawCircle(
          center, radius, Paint()..color = color.withValues(alpha: 0.18));
      canvas.drawCircle(
          center,
          radius,
          Paint()
            ..color = color.withValues(alpha: 0.8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      if (mine.capturingOwnerId != null) {
        canvas.drawArc(
            Rect.fromCircle(center: center, radius: radius + 3),
            -math.pi / 2,
            math.pi * 2 * mine.captureFraction,
            false,
            Paint()
              ..color = ownerColors[mine.capturingOwnerId] ?? Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4);
      }
      final label = TextPainter(
        text: TextSpan(
            text: '⛏ ${mine.size.nameAr}',
            style: const TextStyle(color: Colors.white, fontSize: 10)),
        textDirection: TextDirection.rtl,
      )..layout();
      label.paint(canvas,
          Offset(center.dx - label.width / 2, center.dy - label.height / 2));
    }
    for (final pile in match.piles) {
      final c = camera.worldToScreen(pile.x, pile.y, 0, size);
      final path = Path()
        ..moveTo(c.dx, c.dy - 6)
        ..lineTo(c.dx + 5, c.dy)
        ..lineTo(c.dx, c.dy + 6)
        ..lineTo(c.dx - 5, c.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = const Color(0xFFFFC857));
      canvas.drawPath(
          path,
          Paint()
            ..color = Colors.black54
            ..style = PaintingStyle.stroke);
    }

    // Heroes.
    final localOwner = match.localHero.ownerId;
    for (final state in match.heroes) {
      final hero = heroes[state.id];
      if (hero == null) continue;
      if (state.ownerId != localOwner &&
          !match.visibleToLocal(state.x, state.y)) {
        continue;
      }
      final screen = camera.worldToScreen(state.x, state.y, 0, size);
      drawables.add(_Drawable(
        screen.dy,
        (canvas) {
          final heroSize = 46.0;
          hero.position = Offset(heroSize / 2, heroSize * 0.88);
          hero.height = heroSize * 0.85;
          canvas.save();
          canvas.translate(screen.dx - heroSize / 2, screen.dy - heroSize);
          hero.paint(canvas);
          canvas.restore();
          // Plan: names above heroes in each player's colour.
          final name = TextPainter(
            text: TextSpan(
              text: state.ownerId == localOwner
                  ? 'أنت'
                  : 'بوت ${state.ownerId.substring(1)}',
              style: TextStyle(
                color: ownerColors[state.ownerId] ?? Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                shadows: const [Shadow(blurRadius: 2)],
              ),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          name.paint(
              canvas, Offset(screen.dx - name.width / 2, screen.dy - 66));
          // health bar
          final barWidth = 28.0;
          canvas.drawRect(
              Rect.fromLTWH(
                  screen.dx - barWidth / 2, screen.dy - 52, barWidth, 4),
              Paint()..color = Colors.black54);
          canvas.drawRect(
              Rect.fromLTWH(screen.dx - barWidth / 2, screen.dy - 52,
                  barWidth * state.healthFraction, 4),
              Paint()..color = Colors.lightGreenAccent);
        },
      ));
    }

    // Monsters.
    for (final unit in [...match.liveMonsters, ...match.dyingMonsters]) {
      final view = monsters[unit.id];
      if (unit.ownerId != localOwner &&
          !match.visibleToLocal(unit.positionX, unit.positionY)) {
        continue;
      }
      if (lowQuality) {
        if (!unit.isAlive) continue;
        final p = camera.worldToScreen(unit.positionX, unit.positionY, 0, size);
        drawables.add(_Drawable(p.dy, (canvas) {
          canvas.drawCircle(p.translate(0, -6), 5,
              Paint()..color = ownerColors[unit.ownerId] ?? Colors.redAccent);
          canvas.drawCircle(
              p.translate(0, -6),
              5,
              Paint()
                ..color = Colors.black54
                ..style = PaintingStyle.stroke);
        }));
        continue;
      }
      if (view == null || !view.isReady) continue;
      if (unit.ownerId != localOwner &&
          !match.visibleToLocal(unit.positionX, unit.positionY)) {
        continue;
      }
      final screen =
          camera.worldToScreen(unit.positionX, unit.positionY, 0, size);
      if (screen.dx < -80 ||
          screen.dx > size.width + 80 ||
          screen.dy < -80 ||
          screen.dy > size.height + 80) {
        continue;
      }
      drawables.add(_Drawable(
        screen.dy,
        (canvas) {
          final monsterSize = 42.0;
          view.position = Offset(monsterSize / 2, monsterSize * 0.88);
          view.height = monsterSize * 0.85;
          canvas.save();
          canvas.translate(
              screen.dx - monsterSize / 2, screen.dy - monsterSize);
          view.paint(canvas);
          canvas.restore();
          if (unit.isAlive) {
            final barWidth = 24.0;
            final fraction =
                (unit.health / unit.stats.maxHealth).clamp(0.0, 1.0);
            canvas.drawRect(
                Rect.fromLTWH(
                    screen.dx - barWidth / 2, screen.dy - 46, barWidth, 3),
                Paint()..color = Colors.black54);
            canvas.drawRect(
                Rect.fromLTWH(screen.dx - barWidth / 2, screen.dy - 46,
                    barWidth * fraction, 3),
                Paint()..color = ownerColors[unit.ownerId] ?? Colors.redAccent);
          }
        },
      ));
    }

    // Projectiles.
    for (final projectile in match.projectiles) {
      final screen = camera.worldToScreen(
          projectile.positionX, projectile.positionY, 0.5, size);
      canvas.drawCircle(screen, 4, Paint()..color = const Color(0xFF7DEBFF));
    }

    drawables.sort((a, b) => a.depth.compareTo(b.depth));
    for (final drawable in drawables) {
      drawable.paint(canvas);
    }

    // Fog of war over everything not yet explored.
    if (fog != null) {
      canvas.save();
      canvas.translate(
          size.width / 2 - target.dx * (camera.zoom / ArenaCamera.baseScale),
          size.height / 2 - target.dy * (camera.zoom / ArenaCamera.baseScale));
      canvas.scale(camera.zoom / ArenaCamera.baseScale);
      canvas.drawPicture(fog!);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ArenaPainter oldDelegate) => true;
}

class _Drawable {
  _Drawable(this.depth, this.paint);
  final double depth;
  final void Function(Canvas canvas) paint;
}

void _drawPrism(Canvas canvas, ArenaCamera camera, Size size, ArenaRect rect,
    double height, Color color) {
  final bl0 = camera.worldToScreen(rect.left, rect.bottom, 0, size);
  final br0 = camera.worldToScreen(rect.right, rect.bottom, 0, size);
  final tr0 = camera.worldToScreen(rect.right, rect.top, 0, size);
  final bl1 = camera.worldToScreen(rect.left, rect.bottom, height, size);
  final br1 = camera.worldToScreen(rect.right, rect.bottom, height, size);
  final tr1 = camera.worldToScreen(rect.right, rect.top, height, size);
  final tl1 = camera.worldToScreen(rect.left, rect.top, height, size);

  final sidePaint = Paint()..color = color.withValues(alpha: 0.72);
  final topPaint = Paint()..color = color;

  // South face
  canvas.drawPath(
    ui.Path()
      ..moveTo(bl0.dx, bl0.dy)
      ..lineTo(br0.dx, br0.dy)
      ..lineTo(br1.dx, br1.dy)
      ..lineTo(bl1.dx, bl1.dy)
      ..close(),
    sidePaint,
  );
  // East face
  canvas.drawPath(
    ui.Path()
      ..moveTo(br0.dx, br0.dy)
      ..lineTo(tr0.dx, tr0.dy)
      ..lineTo(tr1.dx, tr1.dy)
      ..lineTo(br1.dx, br1.dy)
      ..close(),
    sidePaint,
  );
  // Top
  canvas.drawPath(
    ui.Path()
      ..moveTo(tl1.dx, tl1.dy)
      ..lineTo(tr1.dx, tr1.dy)
      ..lineTo(br1.dx, br1.dy)
      ..lineTo(bl1.dx, bl1.dy)
      ..close(),
    topPaint,
  );
}

Color _campColor(ArenaCampType type) {
  switch (type) {
    case ArenaCampType.goblin:
      return const Color(0xFF7A5D3A);
    case ArenaCampType.wolf:
      return const Color(0xFF8A6A3A);
    case ArenaCampType.golem:
      return const Color(0xFF6A6A6A);
    case ArenaCampType.crystalDrake:
      return const Color(0xFF5A3A7A);
  }
}
