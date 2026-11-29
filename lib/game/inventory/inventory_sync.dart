import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../social/social_service.dart' show SocialRpc;
import 'inventory.dart';

/// Keeps the device inventory in step with the account copy
/// (supabase/migrations/202611290002_inventory_sync.sql).
///
/// Offline play keeps working: failed uploads leave the inventory marked
/// dirty and are retried on the next change or app start.
class InventorySync {
  InventorySync(this._rpc);

  final SocialRpc _rpc;

  static const String revisionKey = 'inventory.syncedRevision';
  static const String dirtyKey = 'inventory.dirty';

  Future<(Map<String, dynamic>, int)?> _pull() async {
    final rows = await _rpc('load_inventory', const {});
    if (rows is! List || rows.isEmpty) return null;
    final row = (rows.first as Map).cast<String, dynamic>();
    return (
      (row['data'] as Map).cast<String, dynamic>(),
      (row['revision'] as num).toInt(),
    );
  }

  Future<int> _push(Inventory inv, int expectedRevision) async =>
      ((await _rpc('save_inventory', {
        'p_data': inv.toJson(),
        'p_expected_revision': expectedRevision,
      })) as num)
          .toInt();

  /// Marks local changes that still need uploading.
  static Future<void> markDirty() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(dirtyKey, true);
    } catch (_) {}
  }

  /// Reconciles local and account copies. Returns the inventory to use.
  ///
  /// * Account newer and no local changes → take the account copy.
  /// * Both changed → keep the copy with more account power (never lose
  ///   the stronger progress), then upload it.
  /// * Only local changes → upload.
  Future<Inventory> reconcile(Inventory local) async {
    final prefs = await SharedPreferences.getInstance();
    final synced = prefs.getInt(revisionKey) ?? 0;
    final dirty = prefs.getBool(dirtyKey) ?? true;
    final remote = await _pull();

    var chosen = local;
    var expected = remote?.$2 ?? 0;
    if (remote != null && remote.$2 > synced) {
      final remoteInv = Inventory.fromJson(remote.$1);
      if (!dirty || remoteInv.accountPower >= local.accountPower) {
        chosen = remoteInv;
      }
      if (!dirty) {
        await prefs.setInt(revisionKey, remote.$2);
        return chosen;
      }
    } else if (remote != null) {
      expected = remote.$2;
    }
    if (dirty || remote == null || !identical(chosen, local)) {
      final revision = await _push(chosen, expected);
      await prefs.setInt(revisionKey, revision);
      await prefs.setBool(dirtyKey, false);
    }
    return chosen;
  }

  /// Uploads after a change; on a conflict reconciles once.
  Future<Inventory?> upload(Inventory inv) async {
    final prefs = await SharedPreferences.getInstance();
    final synced = prefs.getInt(revisionKey) ?? 0;
    try {
      final revision = await _push(inv, synced);
      await prefs.setInt(revisionKey, revision);
      await prefs.setBool(dirtyKey, false);
      return null;
    } catch (error) {
      if (error.toString().contains('revision_conflict')) {
        return reconcile(inv);
      }
      debugPrint('Inventory upload deferred: $error');
      return null;
    }
  }
}
