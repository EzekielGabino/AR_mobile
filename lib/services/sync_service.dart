import 'package:scilense_ar_mobile/services/activity_submission_service.dart';
import 'package:scilense_ar_mobile/services/offline_write_queue.dart';
import 'package:scilense_ar_mobile/services/student_notification_service.dart';

/// Flushes [OfflineWriteQueue] when the device can reach Supabase.
class SyncService {
  SyncService._();

  static bool _flushing = false;

  /// Push queued submissions and notification reads. Safe to call often.
  static Future<int> flushPendingWrites() async {
    if (_flushing) return 0;
    _flushing = true;
    var flushed = 0;
    try {
      final items = await OfflineWriteQueue.peekAll();
      if (items.isEmpty) return 0;

      final remaining = <Map<String, dynamic>>[];
      final submissions = ActivitySubmissionService();
      final notifications = StudentNotificationService();

      for (final item in items) {
        final type = item['type'] as String? ?? '';
        try {
          if (type == OfflineWriteQueue.typeSubmitActivity) {
            await submissions.pushQueuedSubmission(item);
            flushed++;
          } else if (type == OfflineWriteQueue.typeMarkRead) {
            final id = item['id']?.toString() ?? '';
            if (id.isNotEmpty) {
              await notifications.pushMarkRead(id);
              flushed++;
            }
          } else if (type == OfflineWriteQueue.typeMarkAllRead) {
            final classId = item['classId']?.toString();
            await notifications.pushMarkAllRead(
              classId: (classId != null && classId.isNotEmpty) ? classId : null,
            );
            flushed++;
          } else {
            remaining.add(item);
          }
        } catch (_) {
          remaining.add(item);
        }
      }

      await OfflineWriteQueue.replaceAll(remaining);
      return flushed;
    } finally {
      _flushing = false;
    }
  }
}
