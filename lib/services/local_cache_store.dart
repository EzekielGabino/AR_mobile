import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// JSON list/map cache in SharedPreferences for offline reads.
///
/// Keeps an in-memory copy after the first decode so offline UI does not
/// re-read and re-parse SharedPreferences on every screen open.
class LocalCacheStore {
  LocalCacheStore._();

  static SharedPreferences? _prefs;
  static final Map<String, Object?> _memory = {};

  /// Prefer this for network attempts when a cache already exists.
  static const Duration shortNetworkTimeout = Duration(seconds: 3);

  /// First load / no cache yet.
  static const Duration networkTimeout = Duration(seconds: 8);

  static String _syncedKey(String key) => '${key}__synced_at';

  static Future<SharedPreferences> _prefsInstance() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  static Future<void> putList(String key, List<Map<String, dynamic>> items) async {
    final prefs = await _prefsInstance();
    final encoded = jsonEncode(items);
    await prefs.setString(key, encoded);
    await prefs.setString(
      _syncedKey(key),
      DateTime.now().toUtc().toIso8601String(),
    );
    _memory[key] = items
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  static Future<List<Map<String, dynamic>>?> getList(String key) async {
    final mem = _memory[key];
    if (mem is List<Map<String, dynamic>>) {
      return mem.map((e) => Map<String, dynamic>.from(e)).toList();
    }

    final prefs = await _prefsInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final list = decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
      _memory[key] = list;
      return list.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> putMap(String key, Map<String, dynamic> map) async {
    final prefs = await _prefsInstance();
    final copy = Map<String, dynamic>.from(map);
    await prefs.setString(key, jsonEncode(copy));
    await prefs.setString(
      _syncedKey(key),
      DateTime.now().toUtc().toIso8601String(),
    );
    _memory[key] = copy;
  }

  static Future<Map<String, dynamic>?> getMap(String key) async {
    final mem = _memory[key];
    if (mem is Map<String, dynamic>) {
      return Map<String, dynamic>.from(mem);
    }

    final prefs = await _prefsInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      _memory[key] = map;
      return Map<String, dynamic>.from(map);
    } catch (_) {
      return null;
    }
  }

  static Future<DateTime?> lastSynced(String key) async {
    final prefs = await _prefsInstance();
    final raw = prefs.getString(_syncedKey(key));
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static Future<void> remove(String key) async {
    final prefs = await _prefsInstance();
    await prefs.remove(key);
    await prefs.remove(_syncedKey(key));
    _memory.remove(key);
  }

  /// Warm prefs + optional keys at app start (non-blocking for callers).
  static Future<void> warmUp([List<String> keys = const []]) async {
    await _prefsInstance();
    for (final key in keys) {
      await getList(key);
      await getMap(key);
    }
  }

  static String practiceLabs() => 'cache_practice_labs_v1';

  static String classActivities(String classId) =>
      'cache_class_activities_v1_$classId';

  static String mySubmissions(String classId, String studentId) =>
      'cache_my_submissions_v1_${classId}_$studentId';

  static String announcements(String classId) =>
      'cache_announcements_v1_$classId';

  static String notifications(String classId) =>
      'cache_notifications_v1_$classId';

  static String profile(String userId) => 'cache_profile_v1_$userId';

  static String classInfo(String classId) => 'cache_class_info_v1_$classId';

  static String classMembers(String classId) =>
      'cache_class_members_v1_$classId';
}
