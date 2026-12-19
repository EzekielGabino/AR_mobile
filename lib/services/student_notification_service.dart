import 'package:scilense_ar_mobile/services/local_cache_store.dart';
import 'package:scilense_ar_mobile/services/offline_write_queue.dart';
import 'package:scilense_ar_mobile/services/supabase_service.dart';

class StudentNotificationService {
  final _client = SupabaseService.client;

  Future<List<Map<String, dynamic>>> listMine({
    String? classId,
    int limit = 50,
    bool preferCache = false,
  }) async {
    final cacheKey = LocalCacheStore.notifications(classId ?? 'all');
    final cached = await LocalCacheStore.getList(cacheKey);
    if (preferCache && cached != null) return cached;
    try {
      var query = _client.from('student_notifications').select();
      if (classId != null && classId.isNotEmpty) {
        query = query.eq('class_id', classId);
      }
      final rows = await query
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(
            cached != null
                ? LocalCacheStore.shortNetworkTimeout
                : LocalCacheStore.networkTimeout,
          );
      final list = List<Map<String, dynamic>>.from(
        (rows as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      await LocalCacheStore.putList(cacheKey, list);
      return list;
    } catch (_) {
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<void> markRead(String id, {String? classId}) async {
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      await _client
          .from('student_notifications')
          .update({'read_at': now})
          .eq('id', id)
          .timeout(LocalCacheStore.shortNetworkTimeout);
      await _patchLocalReadAt(id: id, readAt: now, classId: classId);
    } catch (_) {
      await OfflineWriteQueue.enqueue({
        'type': OfflineWriteQueue.typeMarkRead,
        'id': id,
      });
      await _patchLocalReadAt(id: id, readAt: now, classId: classId);
    }
  }

  Future<void> markAllRead({String? classId}) async {
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      var query = _client.from('student_notifications').update({
        'read_at': now,
      }).isFilter('read_at', null);
      if (classId != null && classId.isNotEmpty) {
        query = query.eq('class_id', classId);
      }
      await query.timeout(LocalCacheStore.shortNetworkTimeout);
      await _patchLocalAllRead(classId: classId, readAt: now);
    } catch (_) {
      await OfflineWriteQueue.enqueue({
        'type': OfflineWriteQueue.typeMarkAllRead,
        'classId': classId,
      });
      await _patchLocalAllRead(classId: classId, readAt: now);
    }
  }

  /// Used by [SyncService]. Throws on failure so the item stays queued.
  Future<void> pushMarkRead(String id) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _client
        .from('student_notifications')
        .update({'read_at': now})
        .eq('id', id)
        .timeout(LocalCacheStore.shortNetworkTimeout);
  }

  Future<void> pushMarkAllRead({String? classId}) async {
    final now = DateTime.now().toUtc().toIso8601String();
    var query = _client.from('student_notifications').update({
      'read_at': now,
    }).isFilter('read_at', null);
    if (classId != null && classId.isNotEmpty) {
      query = query.eq('class_id', classId);
    }
    await query.timeout(LocalCacheStore.shortNetworkTimeout);
  }

  Future<void> _patchLocalReadAt({
    required String id,
    required String readAt,
    String? classId,
  }) async {
    final keys = <String>[LocalCacheStore.notifications('all')];
    if (classId != null && classId.isNotEmpty) {
      keys.add(LocalCacheStore.notifications(classId));
    }
    for (final key in keys) {
      final list = await LocalCacheStore.getList(key);
      if (list == null) continue;
      var changed = false;
      for (final n in list) {
        if (n['id']?.toString() == id) {
          n['read_at'] = readAt;
          changed = true;
        }
      }
      if (changed) await LocalCacheStore.putList(key, list);
    }
  }

  Future<void> _patchLocalAllRead({
    String? classId,
    required String readAt,
  }) async {
    final keys = <String>[LocalCacheStore.notifications('all')];
    if (classId != null && classId.isNotEmpty) {
      keys.add(LocalCacheStore.notifications(classId));
    }
    for (final key in keys) {
      final list = await LocalCacheStore.getList(key);
      if (list == null) continue;
      for (final n in list) {
        n['read_at'] ??= readAt;
      }
      await LocalCacheStore.putList(key, list);
    }
  }

  Future<int> unreadCount({String? classId}) async {
    try {
      var query = _client
          .from('student_notifications')
          .select('id')
          .isFilter('read_at', null);
      if (classId != null && classId.isNotEmpty) {
        query = query.eq('class_id', classId);
      }
      final rows = await query.timeout(LocalCacheStore.shortNetworkTimeout);
      return (rows as List).length;
    } catch (_) {
      final cached = await LocalCacheStore.getList(
        LocalCacheStore.notifications(classId ?? 'all'),
      );
      if (cached == null) return 0;
      return cached.where((n) => n['read_at'] == null).length;
    }
  }
}
