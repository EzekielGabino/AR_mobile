import 'package:scilense_ar_mobile/models/lab_activity_remote.dart';
import 'package:scilense_ar_mobile/services/local_cache_store.dart';
import 'package:scilense_ar_mobile/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Loads practice lab activities from Supabase [practice_lab_activities].
/// Falls back to last successful cache when offline.
class LabActivityService {
  LabActivityService();

  SupabaseClient get _client => SupabaseService.client;

  static const String tableName = 'practice_lab_activities';

  String get _cacheKey => LocalCacheStore.practiceLabs();

  /// All practice activities (list screen).
  Future<List<LabActivityRemote>> fetchAll() async {
    final cached = await LocalCacheStore.getList(_cacheKey);
    try {
      final rows = await _client
          .from(tableName)
          .select()
          .order('title', ascending: true)
          .timeout(
            cached != null
                ? LocalCacheStore.shortNetworkTimeout
                : LocalCacheStore.networkTimeout,
          );
      final maps = (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      await LocalCacheStore.putList(_cacheKey, maps);
      return maps.map((e) => LabActivityRemote.fromSupabase(e)).toList();
    } catch (_) {
      if (cached != null) {
        return cached.map((e) => LabActivityRemote.fromSupabase(e)).toList();
      }
      rethrow;
    }
  }

  /// One-shot stream for widgets that still use StreamBuilder.
  /// Does not require Supabase Realtime on the table.
  Stream<List<LabActivityRemote>> watchAll() async* {
    yield await fetchAll();
  }

  /// Single activity by id (UUID string).
  Future<LabActivityRemote?> fetchById(String id) async {
    if (id.isEmpty) return null;
    try {
      final row = await _client
          .from(tableName)
          .select()
          .eq('id', id)
          .maybeSingle()
          .timeout(LocalCacheStore.shortNetworkTimeout);
      if (row == null) {
        return _fetchByIdFromCache(id);
      }
      final map = Map<String, dynamic>.from(row);
      await _upsertCachedRow(map);
      return LabActivityRemote.fromSupabase(map);
    } catch (_) {
      return _fetchByIdFromCache(id);
    }
  }

  Future<LabActivityRemote?> _fetchByIdFromCache(String id) async {
    final cached = await LocalCacheStore.getList(_cacheKey);
    if (cached == null) return null;
    for (final row in cached) {
      if ((row['id']?.toString() ?? '') == id) {
        return LabActivityRemote.fromSupabase(row);
      }
    }
    return null;
  }

  Future<void> _upsertCachedRow(Map<String, dynamic> row) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final existing = await LocalCacheStore.getList(_cacheKey) ?? [];
    final next = <Map<String, dynamic>>[];
    var found = false;
    for (final e in existing) {
      if ((e['id']?.toString() ?? '') == id) {
        next.add(row);
        found = true;
      } else {
        next.add(e);
      }
    }
    if (!found) next.add(row);
    await LocalCacheStore.putList(_cacheKey, next);
  }

  Stream<LabActivityRemote?> watchById(String id) async* {
    yield await fetchById(id);
  }
}
