import 'package:flutter/material.dart';

import '../../hero/hero_catalog.dart';
import 'equipment.dart';
import 'inventory.dart';
import 'inventory_controller.dart';

String inventoryResultAr(InventoryResult r) => switch (r) {
      InventoryResult.ok => 'تم',
      InventoryResult.notEnoughCoins => 'العملات غير كافية',
      InventoryResult.notEnoughMaterials => 'المواد غير كافية',
      InventoryResult.maxLevel => 'وصل للمستوى الأقصى 40',
      InventoryResult.unknownItem => 'العنصر غير موجود',
      InventoryResult.equipped => 'انزع العنصر قبل بيعه',
      InventoryResult.wrongHero => 'هذا السلاح لبطل آخر',
    };

/// Plan: equipment page with one upgrade page per hero, six slots,
/// upgrade, sell and duplicate-to-material handling.
class EquipmentScreen extends StatefulWidget {
  const EquipmentScreen({
    super.key,
    InventoryController? controller,
    this.initialHeroId,
  }) : _controller = controller;

  final InventoryController? _controller;

  /// Opens a specific hero's upgrade page (from the home hero cards).
  final String? initialHeroId;

  @override
  State<EquipmentScreen> createState() => _EquipmentScreenState();
}

class _EquipmentScreenState extends State<EquipmentScreen> {
  InventoryController get _c =>
      widget._controller ?? InventoryController.instance;
  late String _heroId = widget.initialHeroId ?? heroCatalog.first.id;
  EquipmentSlot? _filter;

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

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _act(
      InventoryResult Function(Inventory) action, String success) async {
    final result = await _c.mutate(action);
    _toast(result == InventoryResult.ok ? success : inventoryResultAr(result));
  }

  @override
  Widget build(BuildContext context) {
    final inv = _c.inventoryOrNull;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأبطال والمعدات'),
          actions: [
            if (inv != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: Text('🪙 ${inv.coins}',
                      key: const ValueKey('equipment-coins')),
                ),
              ),
          ],
        ),
        body: inv == null
            ? const Center(child: CircularProgressIndicator())
            : _body(inv),
      ),
    );
  }

  Widget _body(Inventory inv) {
    final shown = inv.items
        .where((i) => _filter == null || i.slot == _filter)
        .toList()
      ..sort((a, b) => b.power.compareTo(a.power));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final hero in heroCatalog)
              ChoiceChip(
                key: ValueKey('equipment-hero-${hero.id}'),
                selected: _heroId == hero.id,
                avatar: CircleAvatar(backgroundColor: hero.theme.accent),
                label: Text('${hero.nameAr} · ${inv.heroPower(hero.id)}'),
                onSelected: (_) => setState(() => _heroId = hero.id),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(builder: (context) {
          final level = inv.heroLevel(_heroId);
          final maxed = level >= Inventory.maxHeroLevel;
          return Card(
            key: const ValueKey('hero-upgrade-card'),
            child: ListTile(
              leading: const Icon(Icons.military_tech),
              title: Text('مستوى البطل: $level / ${Inventory.maxHeroLevel}'),
              subtitle: Text(maxed
                  ? 'أقصى مستوى'
                  : 'التطوير: 🪙${inv.heroUpgradeCoinCost(level)} + ${inv.heroUpgradeEmblemCost(level)} ${UpgradeMaterial.heroEmblem.nameAr} · القدرات تُفتح عند 1/10/20/30 والأسلحة عند 1/10/20'),
              trailing: FilledButton(
                key: const ValueKey('upgrade-hero'),
                onPressed: maxed
                    ? null
                    : () => _act(
                        (i) => i.upgradeHero(_heroId), 'ارتفع مستوى البطل'),
                child: const Text('تطوير'),
              ),
            ),
          );
        }),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final slot in EquipmentSlot.values)
              _SlotCard(
                slot: slot,
                item: inv.equippedItem(_heroId, slot),
                selected: _filter == slot,
                onTap: () =>
                    setState(() => _filter = _filter == slot ? null : slot),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          [
            for (final m in UpgradeMaterial.values)
              '${m.nameAr}: ${inv.materialOf(m)}',
          ].join(' · '),
          style: const TextStyle(color: Colors.white70),
        ),
        const Divider(),
        Text(
          _filter == null
              ? 'كل المعدات (${shown.length})'
              : '${_filter!.nameAr} (${shown.length})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (shown.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('لا توجد عناصر. افتح الصناديق أو العب المباريات.'),
          ),
        for (final item in shown) _itemTile(inv, item),
      ],
    );
  }

  Widget _itemTile(Inventory inv, EquipmentItem item) {
    final owner = item.template.heroId;
    final wornHere = inv.equipped[_heroId]?[item.slot] == item.uid;
    final canWear = owner == null || owner.name == _heroId;
    final cost = item.isMaxLevel
        ? 'أقصى مستوى'
        : 'تطوير: 🪙${EquipmentBalance.upgradeCoinCost(item.rarity, item.level)}'
            ' + ${EquipmentBalance.upgradeMaterialCost(item.rarity, item.level)} ${item.slot.material.nameAr}';
    return Card(
      key: ValueKey('item-${item.uid}'),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 6, height: 36, color: item.rarity.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${item.template.nameAr} · ${item.rarity.nameAr}',
                          style: TextStyle(
                              color: item.rarity.color,
                              fontWeight: FontWeight.w700)),
                      Text(
                          '${item.slot.nameAr} · مستوى ${item.level} · صحة +${item.health} · هجوم +${item.attack} · قوة ${item.power}',
                          style: const TextStyle(fontSize: 12)),
                      Text(cost,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white60)),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                if (!wornHere && canWear)
                  TextButton(
                    key: ValueKey('equip-${item.uid}'),
                    onPressed: () =>
                        _act((i) => i.equip(_heroId, item.uid), 'تم التجهيز'),
                    child: const Text('تجهيز'),
                  ),
                if (wornHere)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('مجهّز',
                        style: TextStyle(color: Colors.greenAccent)),
                  ),
                TextButton(
                  key: ValueKey('upgrade-${item.uid}'),
                  onPressed: item.isMaxLevel
                      ? null
                      : () => _act((i) => i.upgrade(item.uid), 'تم التطوير'),
                  child: const Text('تطوير'),
                ),
                TextButton(
                  key: ValueKey('sell-${item.uid}'),
                  onPressed: () => _act((i) => i.sell(item.uid),
                      'تم البيع مقابل 🪙${EquipmentBalance.sellPrice(item.rarity, item.level)}'),
                  child: const Text('بيع'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.slot,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final EquipmentSlot slot;
  final EquipmentItem? item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = item?.rarity.color ?? Colors.white24;
    return InkWell(
      key: ValueKey('slot-${slot.name}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 120,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: selected ? Colors.white : color, width: 2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(slot.nameAr, style: const TextStyle(fontSize: 12)),
            Text(
              item == null
                  ? 'فارغ'
                  : '${item!.template.nameAr}\nمستوى ${item!.level}',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
