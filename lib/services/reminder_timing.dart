import 'package:cloud_firestore/cloud_firestore.dart';

const reminderTypes = [
  'Vaccination',
  'Vet Appointment',
  'Medication',
  'Deworming',
  'Grooming',
  'Other',
];

enum ReminderPreference {
  atEvent('At scheduled time', Duration.zero),
  before15('15 minutes before', Duration(minutes: 15)),
  before30('30 minutes before', Duration(minutes: 30)),
  before60('1 hour before', Duration(hours: 1)),
  beforeDay('1 day before', Duration(days: 1)),
  custom('Custom notification date and time', null);

  const ReminderPreference(this.label, this.offset);
  final String label;
  final Duration? offset;

  static ReminderPreference fromData(Object? value) =>
      values.where((item) => item.name == value).firstOrNull ?? atEvent;

  DateTime? notificationAt(DateTime? event, DateTime? customTime) =>
      this == custom ? customTime : event?.subtract(offset!);
}

Timestamp? reminderEventTimestamp(Map<String, dynamic> reminder) {
  final event = reminder['eventDateTime'] ?? reminder['reminderDateTime'];
  return event is Timestamp ? event : null;
}

bool reminderIsOverdue(Map<String, dynamic> reminder, DateTime now) =>
    (reminder['status'] ?? 'upcoming') == 'upcoming' &&
    (reminderEventTimestamp(reminder)?.toDate().isBefore(now) ?? false);

int reminderCalendarDaysUntil(DateTime event, DateTime now) {
  final local = event.toLocal();
  final today = now.toLocal();
  return DateTime.utc(
    local.year,
    local.month,
    local.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
}

String? reminderTimingError(
  DateTime? event,
  DateTime? notification,
  DateTime now, {
  DateTime? existingNotification,
}) {
  if (event == null) return 'Choose the scheduled event date and time.';
  if (!event.isAfter(now)) return 'The scheduled event must be in the future.';
  if (notification == null) return 'Choose the notification date and time.';
  if (!notification.isAfter(now) &&
      !(existingNotification?.isAtSameMomentAs(notification) ?? false)) {
    return 'The notification must be in the future.';
  }
  if (notification.isAfter(event)) {
    return 'The notification must be at or before the event.';
  }
  return null;
}
