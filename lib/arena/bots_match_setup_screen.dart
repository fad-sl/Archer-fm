import 'package:flutter/material.dart';

import '../game/inventory/inventory_controller.dart';
import '../hero/hero_assets.dart';
import '../hero/hero_catalog.dart';
import 'arena_match.dart';
import 'arena_screen.dart';

/// Pre-match screen for a local practice match against three bots.
///
/// The player picks one hero for the whole match and one of the plan's
/// match lengths (10, 20, 30, 45 or 60 minutes).
class BotsMatchSetupScreen extends StatefulWidget {
  const BotsMatchSetupScreen({super.key, this.loaderFactory});

  final HeroLoaderFactory? loaderFactory;

  @override
  State<BotsMatchSetupScreen> createState() => _BotsMatchSetupScreenState();
}

class _BotsMatchSetupScreenState extends State<BotsMatchSetupScreen> {
  String _heroId = heroCatalog.first.id;
  int _minutes = ArenaMatch.allowedDurationsMinutes.first;

  Future<void> _start() async {
    var gearHealth = 0;
    var gearAttack = 0;
    try {
      final inv = await InventoryController.instance.load();
      gearHealth = inv.heroGearHealth(_heroId);
      gearAttack = inv.heroGearAttack(_heroId);
    } catch (error) {
      debugPrint('Gear unavailable, starting without bonuses: $error');
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ArenaScreen(
          loaderFactory: widget.loaderFactory,
          localHeroId: _heroId,
          matchDuration: Duration(minutes: _minutes),
          gearHealth: gearHealth,
          gearAttack: gearAttack,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تدريب ضد البوتات')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('اختر بطلك',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final hero in heroCatalog)
                    ChoiceChip(
                      key: ValueKey('bots-hero-${hero.id}'),
                      selected: _heroId == hero.id,
                      selectedColor: hero.theme.accentSoft,
                      avatar: CircleAvatar(backgroundColor: hero.theme.accent),
                      label: Text('${hero.nameAr} · ${hero.roleAr}'),
                      onSelected: (_) => setState(() => _heroId = hero.id),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const Text('مدة المباراة',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [
                  for (final m in ArenaMatch.allowedDurationsMinutes)
                    ChoiceChip(
                      key: ValueKey('bots-duration-$m'),
                      selected: _minutes == m,
                      label: Text('$m دقيقة'),
                      onSelected: (_) => setState(() => _minutes = m),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'الفوز: آخر لاعب يملك بلورات، أو صاحب أعلى نقاط عند انتهاء الوقت '
                '(وعند التعادل الأكثر بلورات).',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey('bots-start'),
                onPressed: _start,
                icon: const Icon(Icons.play_arrow),
                label: const Text('ابدأ المباراة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
