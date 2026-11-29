import 'package:flutter/material.dart';
import '../arena/bots_match_setup_screen.dart';
import '../game/match/match_loadout_screen.dart';
import '../game/audio/game_audio.dart';
import '../game/controls/control_layout.dart';
import '../game/settings/graphics_quality.dart';
import '../game/feedback/game_feedback_preferences.dart';
import '../game/match/hero_armory_screen.dart';
import '../game/auth/player_account_screen.dart';
import '../game/auth/supabase_account_service.dart';
import '../hero/hero_assets.dart';
import '../hero/hero_catalog.dart';
import '../hero/hero_viewer_screen.dart';
import '../game/inventory/chests_screen.dart';
import '../game/inventory/equipment_screen.dart';
import '../game/inventory/inventory_controller.dart';
import '../game/inventory/monster_roster_screen.dart';
import '../game/social/friends_screen.dart';
import '../game/social/matchmaking_screen.dart';

class ArcherFmHomeScreen extends StatefulWidget {
  const ArcherFmHomeScreen({
    super.key,
    required this.loaderFactory,
    this.accountService,
  });

  final HeroLoaderFactory loaderFactory;
  final SupabaseAccountService? accountService;

  @override
  State<ArcherFmHomeScreen> createState() => _ArcherFmHomeScreenState();
}

class _ArcherFmHomeScreenState extends State<ArcherFmHomeScreen> {
  final InventoryController _inventory = InventoryController.instance;

  @override
  void initState() {
    super.initState();
    _inventory.addListener(_refresh);
    _inventory.load().then((_) {}, onError: (Object error) {
      debugPrint('Inventory unavailable on home: $error');
    });
    final account = widget.accountService;
    if (account != null && account.isSignedIn) {
      // Plan: progress survives reinstall through the account copy.
      _inventory.attachSync(account.inventorySync);
    }
  }

  @override
  void dispose() {
    _inventory.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _open(Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Widget _stat(IconData icon, String text, Key key) => Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: const Color(0xFFFFC857)),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final inv = _inventory.inventoryOrNull;
    final loaderFactory = widget.loaderFactory;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.bolt, size: 30, color: Color(0xFFFFC857)),
                  const SizedBox(width: 6),
                  const Text(
                    'آرتشر إف إم',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
                  ),
                  const Spacer(),
                  _stat(Icons.shield, 'قوة الحساب ${inv?.accountPower ?? '—'}',
                      const ValueKey('home-account-power')),
                  const SizedBox(width: 8),
                  _stat(Icons.monetization_on, '${inv?.coins ?? '—'}',
                      const ValueKey('home-coins')),
                ],
              ),
              const SizedBox(height: 10),
              // Plan: the main screen shows all four heroes.
              Row(
                children: [
                  for (final hero in heroCatalog)
                    Expanded(
                      child: Card(
                        key: ValueKey('home-hero-${hero.id}'),
                        clipBehavior: Clip.antiAlias,
                        color: hero.theme.stageMid,
                        // Plan: separate hero-upgrade entry on the home screen.
                        child: InkWell(
                          onTap: () =>
                              _open(EquipmentScreen(initialHeroId: hero.id)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 10, horizontal: 6),
                            child: Column(
                              children: [
                                Icon(Icons.person_pin,
                                    size: 30, color: hero.theme.accent),
                                Text(hero.nameAr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: hero.theme.accent,
                                        fontWeight: FontWeight.w800)),
                                Text(
                                  'مستوى ${inv?.heroLevel(hero.id) ?? 1} · قوة ${inv?.heroPower(hero.id) ?? '—'}',
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              // Plan: a prominent Play button.
              SizedBox(
                height: 56,
                child: FilledButton.icon(
                  key: const ValueKey('home-play'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFFC857),
                    foregroundColor: Colors.black,
                    textStyle: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                  onPressed: () =>
                      _open(BotsMatchSetupScreen(loaderFactory: loaderFactory)),
                  icon: const Icon(Icons.play_arrow, size: 30),
                  label: const Text('العب الآن · تدريب ضد البوتات'),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  _HomeAction(
                    icon: Icons.sports_esports,
                    title: 'المباراة',
                    subtitle: 'إنشاء غرفة أو الانضمام إلى مباراة',
                    onTap: () => _open(MatchLoadoutScreen(
                        social: widget.accountService?.social)),
                  ),
                  _HomeAction(
                    icon: Icons.groups,
                    title: 'الأبطال',
                    subtitle: 'استعراض الأبطال وحركاتهم',
                    onTap: () =>
                        _open(HeroViewerScreen(loaderFactory: loaderFactory)),
                  ),
                  _HomeAction(
                    icon: Icons.gps_fixed,
                    title: 'ترسانة الأبطال',
                    subtitle: 'الأسلحة والضربات الخاصة',
                    onTap: () => _open(const HeroArmoryScreen()),
                  ),
                  _HomeAction(
                    icon: Icons.shield_outlined,
                    title: 'المعدات',
                    subtitle: 'تجهيز وتطوير وبيع المعدات',
                    onTap: () => _open(const EquipmentScreen()),
                  ),
                  _HomeAction(
                    icon: Icons.pets,
                    title: 'الوحوش',
                    subtitle: 'تطوير أنواع الوحوش وسعة الحمل',
                    onTap: () => _open(const MonsterRosterScreen()),
                  ),
                  _HomeAction(
                    icon: Icons.inventory_2,
                    title: 'الصناديق',
                    subtitle: 'افتح صناديق المعدات والأسلحة',
                    onTap: () => _open(const ChestsScreen()),
                  ),
                  if (widget.accountService != null) ...[
                    _HomeAction(
                      icon: Icons.shuffle,
                      title: 'مطابقة عشوائية',
                      subtitle: 'العب مع 3 لاعبين بنفس مدة المباراة',
                      onTap: () => _open(MatchmakingScreen(
                          social: widget.accountService!.social)),
                    ),
                    _HomeAction(
                      icon: Icons.people,
                      title: 'الأصدقاء',
                      subtitle: 'الطلبات والبحث والدعوات',
                      onTap: () => _open(
                          FriendsScreen(social: widget.accountService!.social)),
                    ),
                  ],
                  if (widget.accountService != null)
                    _HomeAction(
                      icon: Icons.account_circle,
                      title: 'حساب اللاعب',
                      subtitle: 'الملف الشخصي والرصيد',
                      onTap: () => _open(PlayerAccountScreen(
                          accountService: widget.accountService!)),
                    ),
                  _HomeAction(
                    icon: Icons.settings,
                    title: 'الإعدادات',
                    subtitle: 'التحكم والصوت والاهتزاز',
                    onTap: () => _open(const GameSettingsScreen()),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'اللعب بلا إعلانات',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF9CCFB0),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeAction extends StatelessWidget {
  const _HomeAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 34, color: const Color(0xFFFFC857)),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GameSettingsScreen extends StatefulWidget {
  const GameSettingsScreen({super.key});

  @override
  State<GameSettingsScreen> createState() => _GameSettingsScreenState();
}

class _GameSettingsScreenState extends State<GameSettingsScreen> {
  bool _hapticsEnabled = GameFeedbackPreferences.hapticsEnabled;
  bool _musicEnabled = GameAudio.instance.musicEnabled;
  bool _effectsEnabled = GameAudio.instance.effectsEnabled;

  Future<void> _toggleMusic(bool enabled) async {
    setState(() => _musicEnabled = enabled);
    await GameAudio.instance.setMusicEnabled(enabled);
  }

  Future<void> _toggleEffects(bool enabled) async {
    setState(() => _effectsEnabled = enabled);
    await GameAudio.instance.setEffectsEnabled(enabled);
    if (enabled) GameAudio.instance.effect('swish');
  }

  Future<void> _toggleHaptics(bool enabled) async {
    GameFeedbackPreferences.hapticsEnabled = enabled;
    setState(() => _hapticsEnabled = enabled);
    if (enabled) await GameFeedbackPreferences.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SwitchListTile(
            value: _hapticsEnabled,
            onChanged: _toggleHaptics,
            secondary: const Icon(Icons.vibration),
            title: const Text('الاهتزاز'),
            subtitle: const Text(
                'استجابة لمسية عند الهجوم والقدرات وتغيير الهدف والشراء'),
          ),
          const Divider(),
          StatefulBuilder(
            builder: (context, refresh) {
              final sensitivity = GameFeedbackPreferences.movementSensitivity;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    leading: const Icon(Icons.gamepad_outlined),
                    title: const Text('حساسية عصا الحركة'),
                    subtitle: Text('${(sensitivity * 100).round()}٪'),
                  ),
                  Slider(
                    value: sensitivity,
                    min: 0.5,
                    max: 1.5,
                    divisions: 10,
                    label: '${(sensitivity * 100).round()}٪',
                    onChanged: (value) {
                      GameFeedbackPreferences.setMovementSensitivity(value);
                      refresh(() {});
                    },
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'اضبط سرعة استجابة العصا بين 50٪ و150٪',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              );
            },
          ),
          const Divider(),
          SwitchListTile(
            key: const ValueKey('settings-music'),
            value: _musicEnabled,
            onChanged: _toggleMusic,
            secondary: const Icon(Icons.music_note_outlined),
            title: const Text('الموسيقى'),
            subtitle: const Text('موسيقى المعركة أثناء المباراة'),
          ),
          SwitchListTile(
            key: const ValueKey('settings-effects'),
            value: _effectsEnabled,
            onChanged: _toggleEffects,
            secondary: const Icon(Icons.volume_up_outlined),
            title: const Text('المؤثرات الصوتية'),
            subtitle: const Text('أصوات الضربات والانفجارات والإصابات'),
          ),
          StatefulBuilder(
            builder: (context, refresh) => ListTile(
              key: const ValueKey('settings-graphics'),
              leading: const Icon(Icons.high_quality_outlined),
              title: const Text('جودة الرسوم'),
              subtitle: const Text('التلقائي يخفّضها إذا كان الجهاز بطيئاً'),
              trailing: SegmentedButton<GraphicsQuality>(
                showSelectedIcon: false,
                segments: [
                  for (final q in GraphicsQuality.values)
                    ButtonSegment(value: q, label: Text(q.nameAr)),
                ],
                selected: {GraphicsSettings.quality},
                onSelectionChanged: (v) async {
                  await GraphicsSettings.set(v.first);
                  refresh(() {});
                },
              ),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.screen_rotation),
            title: Text('اتجاه الشاشة'),
            subtitle: Text('اللعب بالوضع الأفقي'),
          ),
          const ListTile(
            leading: Icon(Icons.block),
            title: Text('الإعلانات'),
            subtitle: Text('لا توجد إعلانات داخل اللعبة'),
          ),
          const Divider(),
          StatefulBuilder(
            builder: (context, refresh) {
              void update(VoidCallback change) {
                change();
                refresh(() {});
                ControlLayout.save();
              }

              return Column(
                key: const ValueKey('settings-controls'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ListTile(
                    leading: Icon(Icons.open_with),
                    title: Text('أزرار التحكم'),
                    subtitle: Text('الحركة يساراً والهجوم والقدرات يميناً'),
                  ),
                  ListTile(
                    title:
                        Text('الحجم: ${(ControlLayout.scale * 100).round()}٪'),
                  ),
                  Slider(
                    key: const ValueKey('settings-control-scale'),
                    value: ControlLayout.scale,
                    min: ControlLayout.minScale,
                    max: ControlLayout.maxScale,
                    divisions: 8,
                    onChanged: (v) => update(() => ControlLayout.set(scale: v)),
                  ),
                  ListTile(
                    title: Text(
                        'البعد عن أسفل الشاشة: ${ControlLayout.bottomOffset.round()}'),
                  ),
                  Slider(
                    key: const ValueKey('settings-control-bottom'),
                    value: ControlLayout.bottomOffset,
                    max: ControlLayout.maxOffset,
                    divisions: 8,
                    onChanged: (v) =>
                        update(() => ControlLayout.set(bottomOffset: v)),
                  ),
                  ListTile(
                    title: Text(
                        'البعد عن حافتي الشاشة: ${ControlLayout.sideOffset.round()}'),
                  ),
                  Slider(
                    key: const ValueKey('settings-control-side'),
                    value: ControlLayout.sideOffset,
                    max: ControlLayout.maxOffset,
                    divisions: 8,
                    onChanged: (v) =>
                        update(() => ControlLayout.set(sideOffset: v)),
                  ),
                  SwitchListTile(
                    key: const ValueKey('settings-control-swap'),
                    value: ControlLayout.swapSides,
                    title: const Text('تبديل الجهتين'),
                    subtitle: const Text('عصا الحركة يميناً والهجوم يساراً'),
                    onChanged: (v) =>
                        update(() => ControlLayout.set(swapSides: v)),
                  ),
                  TextButton(
                    onPressed: () => update(ControlLayout.reset),
                    child: const Text('استعادة الوضع الافتراضي'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
