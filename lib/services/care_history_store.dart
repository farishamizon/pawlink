import 'package:cloud_firestore/cloud_firestore.dart';

enum CareHistoryKind {
  vaccination('vaccinations', 'Vaccination'),
  visit('appointments', 'Vet Appointment');

  const CareHistoryKind(this.collection, this.reminderType);
  final String collection;
  final String reminderType;

  static CareHistoryKind? fromReminder(Object? type) => switch (type) {
    'Vaccination' => vaccination,
    'Vet Appointment' => visit,
    _ => null,
  };
}

bool isMedicalNote(Map<String, dynamic> entry) =>
    entry['entryKind'] == 'medical';

class CareHistoryStore {
  const CareHistoryStore(this.db);

  final FirebaseFirestore db;

  Future<void> setReminderCompleted(String id, bool completed) => db
      .collection('reminders')
      .doc(id)
      .update({'status': completed ? 'completed' : 'upcoming'});

  String? linkedRecordId(
    CareHistoryKind kind,
    String reminderId,
    Map<String, dynamic> reminder,
  ) {
    final sourceLink = switch (kind) {
      CareHistoryKind.vaccination => ('vaccination', 'scheduled'),
      CareHistoryKind.visit => ('appointment', 'appointment'),
    };
    final sourceId = reminder['sourceId'];
    if (reminder['sourceType'] == sourceLink.$1 &&
        reminder['sourceSlot'] == sourceLink.$2 &&
        sourceId is String &&
        sourceId.isNotEmpty &&
        !sourceId.contains('/')) {
      return sourceId;
    }
    if (reminder.containsKey('sourceType')) return null;

    // Older reminders may only have the deterministic document ID.
    final legacy = switch (kind) {
      CareHistoryKind.vaccination => RegExp(r'^vaccination_([^/]+)_scheduled$'),
      CareHistoryKind.visit => RegExp(r'^appointment_([^/]+)$'),
    };
    return legacy.firstMatch(reminderId)?.group(1);
  }

  Future<Map<String, dynamic>?> readLinkedRecord({
    required String petId,
    required CareHistoryKind kind,
    required String reminderId,
    required Map<String, dynamic> reminder,
  }) async {
    final linked = linkedRecordId(kind, reminderId, reminder);
    if (linked == null) return null;
    final doc = await db
        .collection('pets')
        .doc(petId)
        .collection(kind.collection)
        .doc(linked)
        .get(const GetOptions(source: Source.server));
    return doc.data();
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _nextDoseReminders(
    String ownerId,
    String petId,
    String recordId,
  ) async {
    final reminders = await db
        .collection('reminders')
        .where('ownerId', isEqualTo: ownerId)
        .get(const GetOptions(source: Source.server));
    return reminders.docs.where((doc) {
      final data = doc.data();
      return data['petId'] == petId &&
          (doc.id == 'vaccination_${recordId}_nextDose' ||
              (data['sourceType'] == 'vaccination' &&
                  data['sourceId'] == recordId &&
                  data['sourceSlot'] == 'nextDose'));
    }).toList();
  }

  Future<DateTime?> readScheduledNextDose(
    String ownerId,
    String petId,
    String recordId,
  ) async {
    final rows = await _nextDoseReminders(ownerId, petId, recordId);
    final active = rows
        .where((doc) => doc.data()['status'] == 'upcoming')
        .toList();
    if (active.isEmpty) return null;
    final target = active
        .firstWhere(
          (doc) => doc.id == 'vaccination_${recordId}_nextDose',
          orElse: () => active.first,
        )
        .data();
    final date = target['eventDateTime'] ?? target['reminderDateTime'];
    return date is Timestamp ? date.toDate() : null;
  }

  Future<void> save({
    required String ownerId,
    required String petId,
    required CareHistoryKind kind,
    required String manualRecordId,
    required String title,
    required String clinic,
    required String notes,
    required DateTime eventDate,
    DateTime? nextDose,
    String? reminderId,
    Map<String, dynamic>? reminder,
  }) async {
    final now = DateTime.now();
    if (title.trim().isEmpty ||
        eventDate.isAfter(now) ||
        (nextDose != null &&
            (!nextDose.isAfter(now) || kind != CareHistoryKind.vaccination))) {
      throw StateError('Check the care date and next-dose date.');
    }

    final pet = db.collection('pets').doc(petId);
    final reminders = db.collection('reminders');
    final linkedId = reminderId == null || reminder == null
        ? null
        : linkedRecordId(kind, reminderId, reminder);
    final record = pet
        .collection(kind.collection)
        .doc(
          linkedId ??
              (reminderId == null ? manualRecordId : 'history_$reminderId'),
        );
    final nextId = 'vaccination_${record.id}_nextDose';

    // A missing reminder document cannot be read directly by a client. Use
    // the owner-scoped query before the transaction to locate existing links.
    final existingNext = kind == CareHistoryKind.vaccination && linkedId != null
        ? await _nextDoseReminders(ownerId, petId, record.id)
        : <QueryDocumentSnapshot<Map<String, dynamic>>>[];

    await db.runTransaction((tx) async {
      final currentPet = await tx.get(pet);
      final previous = await tx.get(record);
      if (!currentPet.exists || currentPet.get('ownerId') != ownerId) {
        throw StateError('This pet is unavailable.');
      }
      if (reminderId != null) {
        final currentReminder = (await tx.get(reminders.doc(reminderId)))
            .data();
        if (currentReminder == null ||
            currentReminder['ownerId'] != ownerId ||
            currentReminder['petId'] != petId ||
            currentReminder['status'] != 'completed' ||
            CareHistoryKind.fromReminder(currentReminder['type']) != kind ||
            linkedRecordId(kind, reminderId, currentReminder) != linkedId) {
          throw StateError('Complete the reminder before saving its history.');
        }
      }
      if (linkedId != null && !previous.exists) {
        throw StateError('The linked care record is unavailable.');
      }
      if (previous.data()?['status'] == 'Completed') return;
      if (previous.data()?['status'] == 'Cancelled') {
        throw StateError('The linked appointment was cancelled.');
      }

      final existing = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final candidate in existingNext) {
        final current = await tx.get(candidate.reference);
        if (current.exists) existing.add(current);
      }
      final date = Timestamp.fromDate(eventDate);
      tx.set(record, {
        if (kind == CareHistoryKind.vaccination) ...{
          'vaccineName': title.trim(),
          'vaccinationDate': previous.data()?['vaccinationDate'] ?? date,
          'actualVaccinationDate': date,
          'nextDueDate': nextDose == null ? null : Timestamp.fromDate(nextDose),
        } else ...{
          'appointmentType': title.trim(),
          'appointmentDate': previous.data()?['appointmentDate'] ?? date,
          'actualVisitDate': date,
        },
        'clinic': clinic.trim(),
        'notes': notes.trim(),
        'status': 'Completed',
        'completedAt': FieldValue.serverTimestamp(),
        if (!previous.exists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (kind != CareHistoryKind.vaccination) return;
      if (nextDose == null) {
        for (final old in existing) {
          if (old.get('status') == 'upcoming' &&
              !old.data()!.containsKey('eventDateTime')) {
            tx.delete(old.reference);
          }
        }
        return;
      }

      final details = {
        'petName': currentPet.data()?['name'] as String? ?? 'Pet',
        'title': 'Next Dose - ${title.trim()}',
        'type': 'Vaccination',
        'reminderDateTime': Timestamp.fromDate(nextDose),
        'notes': 'Clinic: ${clinic.trim()}',
      };
      if (existing.isEmpty) {
        tx.set(reminders.doc(nextId), {
          ...details,
          'ownerId': ownerId,
          'petId': petId,
          'createdAt': FieldValue.serverTimestamp(),
          'status': 'upcoming',
          'sourceType': 'vaccination',
          'sourceId': record.id,
          'sourceSlot': 'nextDose',
        });
      } else {
        // Keep a legacy ID and its status so resaving cannot duplicate a link.
        final target = existing.firstWhere(
          (doc) => doc.id == nextId,
          orElse: () => existing.first,
        );
        if (!target.data()!.containsKey('eventDateTime')) {
          tx.update(target.reference, details);
        }
      }
    });
  }
}
