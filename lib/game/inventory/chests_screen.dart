import 'package:flutter/material.dart';

import 'equipment.dart';
import 'equipment_screen.dart' show inventoryResultAr;
import 'inventory.dart';
import 'inventory_controller.dart';

/// Plan: chests contain equipment and weapons only, bought with the
/// permanent currency (no real money, no ads).
class ChestsScreen extends StatefulWidget {
  const ChestsScreen({super.key, InventoryController? controller})
      : _controller = controller;

  final InventoryController? _controller;

  @override
  State<ChestsScreen> createState() => _ChestsScreenState();
}

class _ChestsScreenState extends State<ChestsScreen> {
  InventoryController get _c =>
      widget._controller ?? InventoryController.instance;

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

  Future<void> _buy(ChestType chest) async {
    final (result, reward) = await _c.mutate((inv) => inv.buyChest(chest));
    if (!mounted) return;
    if (result != InventoryResult.ok || reward == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(inventoryResultAr(result))));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('فتحت ${chest.nameAr}'),
          content: ChestRewardList(reward: reward),
          actions: [
            TextButton(
              key: const ValueKey('chest-reward-ok'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('رائع'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inv = _c.inventoryOrNull;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الصناديق'),
          actions: [
            if (inv != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(child: Text('🪙 ${inv.coins}')),
              ),
          ],
        ),
        body: inv == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'الصناديق تحتوي على معدات وأسلحة فقط. العنصر المكرر يتحول إلى مواد تطوير.',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 12),
                  for (final chest in ChestType.values)
                    Card(
                      child: ListTile(
                        leading: Icon(Icons.inventory_2,
                            color: Rarity.values[chest.index + 1].color),
                        title: Text(chest.nameAr),
                        subtitle:
                            Text('${chest.itemCount} عنصر · ${_odds(chest)}'),
                        trailing: FilledButton(
                          key: ValueKey('buy-${chest.name}'),
                          onPressed: inv.coins >= chest.price
                              ? () => _buy(chest)
                              : null,
                          child: Text('🪙 ${chest.price}'),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  static String _odds(ChestType chest) {
    final weights = chest.rarityWeights;
    final total = weights.reduce((a, b) => a + b);
    return [
      for (var i = 0; i < weights.length; i++)
        if (weights[i] > 0)
          '${Rarity.values[i].nameAr} ${(weights[i] * 100 / total).round()}٪',
    ].join('، ');
  }
}

/// Shows what a chest gave; reused by the match result screen.
class ChestRewardList extends StatelessWidget {
  const ChestRewardList({super.key, required this.reward});

  final ChestReward reward;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in reward.items)
          Text(
              '• ${item.template.nameAr} (${item.slot.nameAr}) · ${item.rarity.nameAr}',
              style: TextStyle(color: item.rarity.color)),
        for (final e in reward.convertedDuplicates.entries)
          Text('• مكرر ← +${e.value} ${e.key.nameAr}',
              style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}
