import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/care_history_store.dart';
import '../services/reminder_timing.dart';
import '../theme/pawlink_style.dart';

class AddReminderScreen extends StatefulWidget {
  const AddReminderScreen({super.key, this.reminderId, this.reminder});

  final String? reminderId;
  final Map<String, dynamic>? reminder;

  @override
  State<AddReminderScreen> createState() => _AddReminderScreenState();
}

class _AddReminderScreenState extends State<AddReminderScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _clinic = TextEditingController();
  final _details = TextEditingController();
  final _notes = TextEditingController();
  final _db = FirebaseFirestore.instance;

  late final String _id =
      widget.reminderId ?? _db.collection('reminders').doc().id;
  late final _pets = _db
      .collection('pets')
      .where('ownerId', isEqualTo: FirebaseAuth.instance.currentUser?.uid)
      .snapshots();
  String? _petId;
  String? _type;
  DateTime? _event;
  DateTime? _custom;
  ReminderPreference _preference = ReminderPreference.atEvent;
  bool _saving = false;
  bool _loading = false;
  String? _error;

  bool get _editing => widget.reminderId != null;
  bool get _clinical => _type == 'Vaccination' || _type == 'Vet Appointment';
  DateTime? get _notification => _preference.notificationAt(_event, _custom);
  DateTime? get _existingNotification {
    final previous = widget.reminder?['reminderDateTime'];
    return previous is Timestamp ? previous.toDate() : null;
  }

  bool get _linked {
    final kind = CareHistoryKind.fromReminder(widget.reminder?['type']);
    return widget.reminder?['sourceType'] != null ||
        (kind != null &&
            _editing &&
            CareHistoryStore(_db).linkedRecordId(kind, _id, widget.reminder!) !=
                null);
  }

  @override
  void initState() {
    super.initState();
    final data = widget.reminder;
    if (data == null) return;
    _petId = data['petId'] as String?;
    final type = data['type'];
    _type = reminderTypes.contains(type) ? type as String : 'Other';
    _title.text = (data['title'] ?? '').toString();
    _notes.text = (data['notes'] ?? '').toString();
    _details.text = (data['details'] ?? '').toString();
    _clinic.text = (data['clinic'] ?? '').toString();
    if (!data.containsKey('clinic') && _notes.text.startsWith('Clinic: ')) {
      _clinic.text = _notes.text.substring(8).trim();
    }
    _event = reminderEventTimestamp(data)?.toDate().toLocal();
    _preference = ReminderPreference.fromData(data['notificationPreference']);
    if (_preference == ReminderPreference.custom &&
        data['reminderDateTime'] is Timestamp) {
      _custom = (data['reminderDateTime'] as Timestamp).toDate().toLocal();
    }
    if (_linked && !data.containsKey('clinic') && _petId != null) {
      _loadLegacyClinic(data);
    }
  }

  Future<void> _loadLegacyClinic(Map<String, dynamic> data) async {
    final kind = CareHistoryKind.fromReminder(data['type']);
    if (kind == null) return;
    _loading = true;
    try {
      final record = await CareHistoryStore(_db).readLinkedRecord(
        petId: _petId!,
        kind: kind,
        reminderId: _id,
        reminder: data,
      );
      if (mounted && record?['clinic'] is String) {
        _clinic.text = record!['clinic'] as String;
      }
    } on FirebaseException {
      if (mounted) _error = 'The linked clinic details could not be loaded. You can enter them here.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [_title, _clinic, _details, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDateTime({required bool custom}) async {
    final now = DateTime.now();
    final start = DateUtils.dateOnly(now);
    final existing = custom ? (_custom ?? _event) : _event;
    final initial = existing != null && !existing.isBefore(start)
        ? existing
        : now;
    final day = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: start,
      lastDate: DateTime(2100, 12, 31),
      helpText: custom ? 'Notification date' : 'Scheduled event date',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: custom ? 'Notification time' : 'Scheduled event time',
    );
    if (time == null || !mounted) return;
    final value = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (value.hour != time.hour || value.minute != time.minute) {
      setState(
        () => _error = 'That time does not exist in your local time zone. Choose another time.',
      );
      return;
    }
    setState(() {
      if (custom) {
        _custom = value;
      } else {
        _event = value;
      }
      _error = null;
    });
  }

  String _format(DateTime date) {
    final local = date.toLocal();
    final locale = MaterialLocalizations.of(context);
    final offset = local.timeZoneOffset.inMinutes;
    final sign = offset < 0 ? '-' : '+';
    final hours = (offset.abs() ~/ 60).toString().padLeft(2, '0');
    final minutes = (offset.abs() % 60).toString().padLeft(2, '0');
    return '${locale.formatMediumDate(local)} at ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))} (UTC$sign$hours:$minutes)';
  }

  Future<void> _save() async {
    if (_saving || _loading || !_form.currentState!.validate()) return;
    final error = reminderTimingError(
      _event,
      _notification,
      DateTime.now(),
      existingNotification: _existingNotification,
    );
    if (_petId == null || error != null) {
      setState(() => _error = error ?? 'Choose a pet.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final reply =
          await FirebaseFunctions.instanceFor(region: 'asia-southeast1')
              .httpsCallable('saveReminderSchedule')
              .call<Map<String, dynamic>>({
                'reminderId': _id,
                'petId': _petId,
                if (_editing)
                  'expectedVersion': widget.reminder?['scheduleVersion'] ?? 0,
                'type': _type,
                'title': _title.text.trim(),
                'clinic': _clinical ? _clinic.text.trim() : '',
                'details': _details.text.trim(),
                'notes': _notes.text.trim(),
                'eventMs': _event!.millisecondsSinceEpoch,
                'preference': _preference.name,
                if (_preference == ReminderPreference.custom)
                  'customMs': _custom!.millisecondsSinceEpoch,
              });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            reply.data['notificationRearmed'] == true
                ? 'Reminder saved. One new notification is scheduled.'
                : 'Reminder saved.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'Could not save the reminder.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: PawLinkStyle.midnight),
    filled: true,
    fillColor: PawLinkStyle.ivory,
    border: OutlineInputBorder(borderRadius: PawLinkStyle.cardRadius),
  );

  Widget _petPicker() {
    if (FirebaseAuth.instance.currentUser == null) {
      return const Text('Sign in to choose a pet and save a reminder.');
    }
    if (_editing) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.pets_outlined),
        title: const Text('Pet'),
        subtitle: Text((widget.reminder?['petName'] ?? 'Pet').toString()),
      );
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _pets,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load pets.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final pets = snapshot.data!.docs
            .where((pet) => pet.data()['deletionStatus'] != 'deleting')
            .toList();
        if (pets.isEmpty) {
          return const Text('Add a pet before scheduling a reminder.');
        }
        return DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: pets.any((pet) => pet.id == _petId) ? _petId : null,
          decoration: _decoration('Pet', Icons.pets_outlined),
          items: pets
              .map(
                (pet) => DropdownMenuItem(
                  value: pet.id,
                  child: Text(
                    (pet.data()['name'] ?? 'Pet').toString(),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _saving ? null : (value) => setState(() => _petId = value),
          validator: (value) => value == null ? 'Choose a pet.' : null,
        );
      },
    );
  }

  (String, String) get _labels => switch (_type) {
    'Vaccination' => ('Vaccine name', 'Dose or series'),
    'Vet Appointment' => ('Visit reason', 'Veterinarian or visit instructions'),
    'Medication' => ('Medication name', 'Dosage or instructions'),
    'Deworming' => ('Deworming treatment', 'Product or dosage'),
    'Grooming' => ('Grooming service', 'Groomer or grooming instructions'),
    _ => ('Reminder title', 'Details'),
  };

  Widget _text(
    TextEditingController controller,
    String label,
    IconData icon,
    int limit, {
    bool required = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_saving,
    maxLength: limit,
    maxLines: controller == _notes ? 3 : 1,
    decoration: _decoration(label, icon),
    validator: (value) =>
        required && (value ?? '').trim().isEmpty ? 'Enter $label.' : null,
  );

  @override
  Widget build(BuildContext context) {
    final (titleLabel, detailsLabel) = _labels;
    final notification = _notification;
    final timingError = _event == null
        ? null
        : reminderTimingError(
            _event,
            notification,
            DateTime.now(),
            existingNotification: _existingNotification,
          );
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.apricot,
        title: Text(_editing ? 'Edit Reminder' : 'Add Reminder'),
      ),
      body: SafeArea(
        child: PawLinkScrollBody(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading) const LinearProgressIndicator(),
                _petPicker(),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _type,
                  decoration: _decoration(
                    'Reminder type',
                    Icons.category_outlined,
                  ),
                  items: reminderTypes
                      .map(
                        (type) =>
                            DropdownMenuItem(value: type, child: Text(type)),
                      )
                      .toList(),
                  onChanged: _saving || _linked
                      ? null
                      : (value) => setState(() {
                          _type = value;
                          _details.clear();
                        }),
                  validator: (value) =>
                      value == null ? 'Choose a reminder type.' : null,
                ),
                const SizedBox(height: 16),
                _text(_title, titleLabel, Icons.title, 120, required: true),
                if (_clinical)
                  _text(
                    _clinic,
                    'Veterinary clinic (optional)',
                    Icons.local_hospital_outlined,
                    160,
                  ),
                _text(
                  _details,
                  '$detailsLabel (optional)',
                  Icons.info_outline,
                  300,
                ),
                _text(_notes, 'Notes (optional)', Icons.notes_outlined, 1000),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _pickDateTime(custom: false),
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    _event == null
                        ? 'Choose scheduled event date and time'
                        : 'Event: ${_format(_event!)}',
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<ReminderPreference>(
                  isExpanded: true,
                  initialValue: _preference,
                  decoration: _decoration(
                    'Notification preference',
                    Icons.notifications_outlined,
                  ),
                  items: ReminderPreference.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.label),
                        ),
                      )
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _preference = value;
                              _error = null;
                            });
                          }
                        },
                ),
                if (_preference == ReminderPreference.custom) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _pickDateTime(custom: true),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      _custom == null
                          ? 'Choose custom notification date and time'
                          : _format(_custom!),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  notification == null
                      ? 'Select dates to see when the notification will be sent.'
                      : 'Notification: ${_format(notification)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (_editing)
                  const Text(
                    'Changing a notification time after an alert was sent schedules one new alert.',
                  ),
                if ((_error ?? timingError) case final message?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _saving || _loading ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save Reminder'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
