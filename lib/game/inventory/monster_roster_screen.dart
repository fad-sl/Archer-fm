import 'package:flutter/material.dart';

import '../../arena/arena_match.dart';
import '../../arena/arena_screen.dart';
import '../../monsters/monster_models.dart';
import 'equipment.dart';
import 'equipment_screen.dart' show inventoryResultAr;
import 'inventory.dart';
import 'inventory_controller.dart';

/// Plan: separate monster-roster page; each monster type is upgraded
/// independently outside matches up to level 40 (HP, attack, speed), and
/// permanent carry capacity can be raised.
class MonsterRosterScreen extends StatefulWidget {
  const MonsterRosterScreen({super.key, InventoryController? controller})
      : _controller = controller;

  final InventoryController? _controller;

  @override
  State<MonsterRosterScreen> createState() => _MonsterRosterScreenState();
}

class _MonsterRosterScreenState extends State<MonsterRosterScreen> {
  InventoryController get _c =>
      widget._controller ?? InventoryController.instance;
  final _catalog = ArenaMatch.defaultCatalog();

  @override
  void initState() {
    super.initState();
    _c.addListener(_refresh);
    _c.load();
  }

  @override
  void dispose() {
    _c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _act(InventoryResult Function(Inventory) action) async {
    final result = await _c.mutate(action);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(result == InventoryResult.ok
              ? 'تم التطوير'
              : inventoryResultAr(result))));
  }

  /// Same growth the match applies to the local army.
  static double _growth(int level) => 1 + 0.03 * (level - 1);

  @override
  Widget build(BuildContext context) {
    final inv = _c.inventoryOrNull;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الوحوش'),
          actions: [
            if (inv != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: Text(
                      '🪙 ${inv.coins} · ${UpgradeMaterial.monsterEssence.nameAr} ${inv.materialOf(UpgradeMaterial.monsterEssence)}'),
                ),
              ),
          ],
        ),
        body: inv == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  for (final type in MonsterType.values)
                    _monsterCard(inv, type),
                  const Divider(),
                  Card(
                    child: ListTile(
                      key: const ValueKey('carry-card'),
                      leading: const Icon(Icons.backpack),
                      title: Text(
                          'سعة حمل الموارد: ${500 + inv.carryBonus} (مستوى ${inv.carryLevel}/${Inventory.maxCarryLevel})'),
                      subtitle: Text(inv.carryLevel >= Inventory.maxCarryLevel
                          ? 'أقصى مستوى'
                          : 'التطوير: 🪙${inv.carryUpgradeCoinCost} + ${inv.carryUpgradeLeatherCost} ${UpgradeMaterial.leather.nameAr} (لديك ${inv.materialOf(UpgradeMaterial.leather)})'),
                      trailing: FilledButton(
                        key: const ValueKey('upgrade-carry-permanent'),
                        onPressed: () => _act((i) => i.upgradeCarry()),
                        child: const Text('تطوير'),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _monsterCard(Inventory inv, MonsterType type) {
    final level = inv.monsterLevel(type.name);
    final base = _catalog[type].baseStats;
    final g = _growth(level);
    final next = _growth(level + 1);
    final maxed = level >= Inventory.maxMonsterLevel;
    return Card(
      key: ValueKey('monster-${type.name}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      '${ArenaScreen.monsterNamesAr[type]} · مستوى $level/${Inventory.maxMonsterLevel}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    'صحة ${(base.maxHealth * g).round()}'
                    '${maxed ? '' : ' → ${(base.maxHealth * next).round()}'}'
                    ' · هجوم ${(base.damage * g).round()}'
                    '${maxed ? '' : ' → ${(base.damage * next).round()}'}'
                    ' · سعر الشراء بالمباراة ${base.purchaseCost}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (!maxed)
                    Text(
                      'التطوير: 🪙${inv.monsterUpgradeCoinCost(level)} + ${inv.monsterUpgradeEssenceCost(level)} ${UpgradeMaterial.monsterEssence.nameAr}',
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white60),
                    ),
                ],
              ),
            ),
            FilledButton(
              key: ValueKey('upgrade-monster-${type.name}'),
              onPressed:
                  maxed ? null : () => _act((i) => i.upgradeMonster(type.name)),
              child: const Text('تطوير'),
            ),
          ],
        ),
      ),
    );
  }
}
