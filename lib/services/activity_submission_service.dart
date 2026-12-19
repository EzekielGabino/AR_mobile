import 'package:scilense_ar_mobile/services/local_cache_store.dart';
import 'package:scilense_ar_mobile/services/offline_write_queue.dart';
import 'package:scilense_ar_mobile/services/supabase_service.dart';

class ActivitySubmissionService {
  dynamic get _client => SupabaseService.client;

  Future<String> submitActivity({
    required String activityId,
    required String classId,
    required String studentId,
    required String activityType,
    required bool simulationCompleted,
    required List<Map<String, dynamic>> answers,
    int? score,
    String? feedback,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'activity_id': activityId,
      'class_id': classId,
      'student_id': studentId,
      'activity_type': activityType,
      'status': 'submitted',
      'started_at': now,
      'submitted_at': now,
      'simulation_completed': simulationCompleted,
      'answers': answers,
      'score': score,
      'feedback': feedback,
    };

    try {
      final row = await _client
          .from('activity_submissions')
          .upsert(payload, onConflict: 'activity_id,student_id')
          .select('id')
          .maybeSingle()
          .timeout(const Duration(seconds: 10));

      await _mergeLocalSubmission(
        classId: classId,
        studentId: studentId,
        activityId: activityId,
        row: {
          ...payload,
          if (row != null) 'id': row['id'],
        },
      );
      return (row?['id'] as String?) ?? '';
    } catch (_) {
      await OfflineWriteQueue.enqueue({
        'type': OfflineWriteQueue.typeSubmitActivity,
        'activityId': activityId,
        'classId': classId,
        'studentId': studentId,
        'activityType': activityType,
        'simulationCompleted': simulationCompleted,
        'answers': answers,
        'score': score,
        'feedback': feedback,
        'submittedAt': now,
      });
      await _mergeLocalSubmission(
        classId: classId,
        studentId: studentId,
        activityId: activityId,
        row: {
          ...payload,
          'id': 'pending_$activityId',
          'pending_sync': true,
        },
      );
      return 'pending_$activityId';
    }
  }

  /// Used by [SyncService] to push one queued submit. Throws on failure.
  Future<void> pushQueuedSubmission(Map<String, dynamic> item) async {
    final activityId = item['activityId']?.toString() ?? '';
    final classId = item['classId']?.toString() ?? '';
    final studentId = item['studentId']?.toString() ?? '';
    if (activityId.isEmpty || classId.isEmpty || studentId.isEmpty) {
      return;
    }

    final answersRaw = item['answers'];
    final answers = <Map<String, dynamic>>[];
    if (answersRaw is List) {
      for (final a in answersRaw) {
        if (a is Map) answers.add(Map<String, dynamic>.from(a));
      }
    }

    final submittedAt =
        item['submittedAt']?.toString() ??
        DateTime.now().toUtc().toIso8601String();
    final payload = {
      'activity_id': activityId,
      'class_id': classId,
      'student_id': studentId,
      'activity_type': item['activityType']?.toString() ?? 'regular',
      'status': 'submitted',
      'started_at': submittedAt,
      'submitted_at': submittedAt,
      'simulation_completed': item['simulationCompleted'] == true,
      'answers': answers,
      'score': item['score'],
      'feedback': item['feedback'],
    };

    final row = await _client
        .from('activity_submissions')
        .upsert(payload, onConflict: 'activity_id,student_id')
        .select('id')
        .maybeSingle()
        .timeout(const Duration(seconds: 10));

    await _mergeLocalSubmission(
      classId: classId,
      studentId: studentId,
      activityId: activityId,
      row: {
        ...payload,
        if (row != null) 'id': row['id'],
        'pending_sync': false,
      },
    );
  }

  Future<void> _mergeLocalSubmission({
    required String classId,
    required String studentId,
    required String activityId,
    required Map<String, dynamic> row,
  }) async {
    final cacheKey = LocalCacheStore.mySubmissions(classId, studentId);
    final existing = await LocalCacheStore.getMap(cacheKey) ?? {};
    existing[activityId] = row;
    await LocalCacheStore.putMap(cacheKey, existing);
  }

  Future<Map<String, dynamic>?> getStudentSubmission({
    required String activityId,
    required String studentId,
  }) async {
    try {
      final row = await _client
          .from('activity_submissions')
          .select()
          .eq('activity_id', activityId)
          .eq('student_id', studentId)
          .maybeSingle()
          .timeout(LocalCacheStore.shortNetworkTimeout);
      if (row == null) return null;
      return Map<String, dynamic>.from(row as Map);
    } catch (_) {
      return null;
    }
  }

  /// activityId → submission row (camel-ish map for UI)
  Future<Map<String, Map<String, dynamic>>> fetchMySubmissions({
    required String classId,
    required String studentId,
    bool preferCache = false,
  }) async {
    final cacheKey = LocalCacheStore.mySubmissions(classId, studentId);

    Map<String, Map<String, dynamic>> fromCache(Map<String, dynamic>? cached) {
      final map = <String, Map<String, dynamic>>{};
      if (cached == null) return map;
      for (final e in cached.entries) {
        final v = e.value;
        if (v is Map) {
          map[e.key] = Map<String, dynamic>.from(v);
        }
      }
      return map;
    }

    final cached = await LocalCacheStore.getMap(cacheKey);
    if (preferCache && cached != null) {
      return fromCache(cached);
    }

    try {
      final rows = await _client
          .from('activity_submissions')
          .select()
          .eq('class_id', classId)
          .eq('student_id', studentId)
          .timeout(
            cached != null
                ? LocalCacheStore.shortNetworkTimeout
                : LocalCacheStore.networkTimeout,
          );

      final map = <String, Map<String, dynamic>>{};
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final aid = m['activity_id'] as String?;
        if (aid != null) map[aid] = m;
      }
      await LocalCacheStore.putMap(cacheKey, map);
      return map;
    } catch (_) {
      final map = fromCache(cached ?? await LocalCacheStore.getMap(cacheKey));
      if (map.isNotEmpty || cached != null) return map;
      rethrow;
    }
  }

  Future<String> markSubmitted({
    required String activityId,
    required String classId,
    required String studentId,
    required String activityType,
    List<Map<String, dynamic>> answers = const [],
    int? score,
    String? feedback,
  }) {
    return submitActivity(
      activityId: activityId,
      classId: classId,
      studentId: studentId,
      activityType: activityType,
      simulationCompleted: false,
      answers: answers,
      score: score,
      feedback: feedback,
    );
  }

  /// True when every approved class member has status returned.
  Future<bool> allStudentsReturned({
    required String activityId,
    required String classId,
  }) async {
    try {
      final members = await _client
          .from('class_members')
          .select('user_id')
          .eq('class_id', classId)
          .eq('status', 'approved');
      final memberIds = <String>{};
      for (final r in (members as List)) {
        final id = (r as Map)['user_id']?.toString();
        if (id != null && id.isNotEmpty) memberIds.add(id);
      }
      if (memberIds.isEmpty) return false;

      final rows = await _client
          .from('activity_submissions')
          .select('student_id, status')
          .eq('activity_id', activityId)
          .eq('class_id', classId);

      final returned = <String>{};
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final sid = m['student_id']?.toString();
        final status = (m['status']?.toString() ?? '').toLowerCase();
        if (sid == null || sid.isEmpty) continue;
        if (status == 'returned') {
          returned.add(sid);
        }
      }
      return memberIds.every(returned.contains);
    } catch (_) {
      return false;
    }
  }

  /// True when every approved class member has a non-draft submission.
  Future<bool> allStudentsSubmitted({
    required String activityId,
    required String classId,
  }) async {
    try {
      final members = await _client
          .from('class_members')
          .select('user_id')
          .eq('class_id', classId)
          .eq('status', 'approved');
      final memberIds = <String>{};
      for (final r in (members as List)) {
        final id = (r as Map)['user_id']?.toString();
        if (id != null && id.isNotEmpty) memberIds.add(id);
      }
      if (memberIds.isEmpty) return false;

      final rows = await _client
          .from('activity_submissions')
          .select('student_id, status')
          .eq('activity_id', activityId)
          .eq('class_id', classId);

      final submitted = <String>{};
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final sid = m['student_id']?.toString();
        final status = (m['status']?.toString() ?? '').toLowerCase();
        if (sid == null || sid.isEmpty) continue;
        if (status == 'submitted' ||
            status == 'returned' ||
            status == 'graded') {
          submitted.add(sid);
        }
      }
      return memberIds.every(submitted.contains);
    } catch (_) {
      return false;
    }
  }
}
