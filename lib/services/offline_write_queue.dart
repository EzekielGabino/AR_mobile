import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Pending writes flushed when the app is online again.
class OfflineWriteQueue {
  OfflineWriteQueue._();

  static const _key = 'offline_write_queue_v1';

  static const typeSubmitActivity = 'submit_activity';
  static const typeMarkRead = 'mark_read';
  static const typeMarkAllRead = 'mark_all_read';

  static Future<List<Map<String, dynamic>>> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(items));
  }

  static Future<void> enqueue(Map<String, dynamic> item) async {
    final items = await _load();
    final type = item['type'] as String? ?? '';
    if (type == typeSubmitActivity) {
      final activityId = item['activityId']?.toString() ?? '';
      final studentId = item['studentId']?.toString() ?? '';
      items.removeWhere(
        (e) =>
            e['type'] == typeSubmitActivity &&
            e['activityId']?.toString() == activityId &&
            e['studentId']?.toString() == studentId,
      );
    }
    items.add({
      ...item,
      'queuedAt': DateTime.now().toUtc().toIso8601String(),
    });
    await _save(items);
  }

  static Future<List<Map<String, dynamic>>> peekAll() => _load();

  static Future<void> replaceAll(List<Map<String, dynamic>> items) =>
      _save(items);

  static Future<int> length() async => (await _load()).length;
}
