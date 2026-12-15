import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/reminder_timing.dart';

void main() {
  final event = DateTime.parse('2027-01-04T00:10:00+08:00');
  final now = event.subtract(const Duration(days: 2));

  test('all six notification preferences calculate absolute times', () {
    final offsets = <ReminderPreference, int>{
      ReminderPreference.atEvent: 0,
      ReminderPreference.before15: 15,
      ReminderPreference.before30: 30,
      ReminderPreference.before60: 60,
      ReminderPreference.beforeDay: 1440,
    };
    for (final entry in offsets.entries) {
      final result = entry.key.notificationAt(event, null)!;
      expect(event.difference(result).inMinutes, entry.value);
      expect(reminderTimingError(event, result, now), isNull);
    }
    final custom = DateTime.parse('2027-01-03T16:00:00Z');
    expect(ReminderPreference.custom.notificationAt(event, custom), custom);
    expect(event.difference(custom), const Duration(minutes: 10));
    expect(ReminderPreference.fromData(null), ReminderPreference.atEvent);
    expect(reminderTypes, hasLength(6));
  });

  test('rejects missing, past, or after-event notification times', () {
    expect(reminderTimingError(event, null, now), isNotNull);
    expect(reminderTimingError(event, now, now), isNotNull);
    expect(
      reminderTimingError(event, event.add(const Duration(seconds: 1)), now),
      isNotNull,
    );
    expect(reminderTimingError(event, event, now), isNull);
    expect(
      reminderTimingError(event, now, now, existingNotification: now),
      isNull,
    );
    expect(
      reminderTimingError(now, now, now, existingNotification: now),
      isNotNull,
    );
  });

  test(
    'overdue follows the event, with legacy fallback and terminal states',
    () {
      final notification = event.subtract(const Duration(hours: 1));
      final between = event.subtract(const Duration(minutes: 30));
      final reminder = <String, dynamic>{
        'eventDateTime': Timestamp.fromDate(event),
        'reminderDateTime': Timestamp.fromDate(notification),
        'status': 'upcoming',
      };
      expect(reminderIsOverdue(reminder, between), isFalse);
      expect(
        reminderIsOverdue(reminder, event.add(const Duration(seconds: 1))),
        isTrue,
      );
      for (final status in ['completed', 'cancelled']) {
        expect(
          reminderIsOverdue({
            ...reminder,
            'status': status,
          }, event.add(const Duration(days: 1))),
          isFalse,
        );
      }
      reminder.remove('eventDateTime');
      expect(
        reminderEventTimestamp(reminder)!
            .toDate()
            .isAtSameMomentAs(notification),
        isTrue,
      );
      expect(reminderIsOverdue(reminder, between), isTrue);
    },
  );
}
