// The local doubles exercise the store's transaction contract without a
// platform plugin. Real rules enforcement is checked by the emulator suite.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/care_history_store.dart';

typedef _Data = Map<String, dynamic>;

void main() {
  final date = DateTime(2024, 8, 12);
  final nextDose = DateTime.now().add(const Duration(days: 30));
  late _MemoryFirestore db;
  late CareHistoryStore store;

  setUp(() {
    db = _MemoryFirestore();
    store = CareHistoryStore(db);
    db.records['pets/pet'] = {'ownerId': 'owner', 'name': 'Synthetic cat'};
  });

  Future<void> save(
    CareHistoryKind kind,
    String id, {
    DateTime? next,
    String owner = 'owner',
  }) => store.save(
    ownerId: owner,
    petId: 'pet',
    kind: kind,
    manualRecordId: 'manual',
    title: 'Confirmed care',
    clinic: 'Clinic',
    notes: '',
    eventDate: date,
    nextDose: next,
    reminderId: id,
    reminder: db.records['reminders/$id'],
  );

  test(
    'skip completes a linked reminder without confirming the medical event',
    () async {
      db.records['reminders/appointment_visit'] = {
        'petId': 'pet',
        'ownerId': 'owner',
        'type': 'Vet Appointment',
        'status': 'upcoming',
      };
      db.records['pets/pet/appointments/visit'] = {'status': 'Scheduled'};
      await store.setReminderCompleted('appointment_visit', true);
      expect(db.records['reminders/appointment_visit']!['status'], 'completed');
      expect(db.records['pets/pet/appointments/visit'], {
        'status': 'Scheduled',
      });
      expect(db.records, hasLength(3));
    },
  );

  test(
    'saving a legacy linked visit is idempotent and reopening keeps history',
    () async {
      const id = 'appointment_visit';
      const path = 'pets/pet/appointments/visit';
      final scheduledDate = Timestamp.fromDate(DateTime(2024, 8, 11));
      db.records['reminders/$id'] = {
        'petId': 'pet',
        'ownerId': 'owner',
        'type': 'Vet Appointment',
        'status': 'upcoming',
      };
      db.records[path] = {
        'status': 'Scheduled',
        'appointmentDate': scheduledDate,
      };
      await store.setReminderCompleted(id, true);
      await save(CareHistoryKind.visit, id);
      final confirmed = {...db.records[path]!};
      expect(confirmed['status'], 'Completed');
      expect(confirmed['appointmentDate'], scheduledDate);
      expect(confirmed['actualVisitDate'], Timestamp.fromDate(date));
      await save(CareHistoryKind.visit, id);
      await store.setReminderCompleted(id, false);
      expect(db.records[path], confirmed);
      expect(db.records['reminders/$id']!['status'], 'upcoming');
      expect(db.records, hasLength(3));
    },
  );

  test('a completed next-dose task creates one separate record and one next reminder', () async {
    const original = 'pets/pet/vaccinations/prior';
    const reminder = 'vaccination_prior_nextDose';
    db.records[original] = {'status': 'Completed', 'vaccineName': 'Prior dose'};
    db.records['reminders/$reminder'] = {
      'petId': 'pet',
      'ownerId': 'owner',
      'type': 'Vaccination',
      'status': 'upcoming',
      'sourceType': 'vaccination',
      'sourceId': 'prior',
      'sourceSlot': 'nextDose',
    };
    await store.setReminderCompleted(reminder, true);
    await save(CareHistoryKind.vaccination, reminder, next: nextDose);
    await save(CareHistoryKind.vaccination, reminder, next: nextDose);
    expect(db.records[original], {
      'status': 'Completed',
      'vaccineName': 'Prior dose',
    });
    const newId = 'history_$reminder';
    expect(db.records['pets/pet/vaccinations/$newId']!['status'], 'Completed');
    final next = db.records['reminders/vaccination_${newId}_nextDose']!;
    expect(next['sourceId'], newId);
    expect(next['sourceSlot'], 'nextDose');
    expect(next['reminderDateTime'], Timestamp.fromDate(nextDose));
    expect(
      db.records.keys.where((path) => path.startsWith('reminders/')),
      hasLength(2),
    );
  });

  test('confirmation reuses an existing legacy next-dose reminder', () async {
    const id = 'vaccination_first_scheduled';
    db.records['pets/pet/vaccinations/first'] = {'status': 'Scheduled'};
    db.records['reminders/$id'] = {
      'petId': 'pet',
      'ownerId': 'owner',
      'type': 'Vaccination',
      'status': 'completed',
    };
    db.records['reminders/legacy-next'] = {
      'petId': 'pet',
      'ownerId': 'owner',
      'type': 'Vaccination',
      'status': 'upcoming',
      'sourceType': 'vaccination',
      'sourceId': 'first',
      'sourceSlot': 'nextDose',
    };
    await save(CareHistoryKind.vaccination, id, next: nextDose);
    expect(
      db.records['reminders/legacy-next']!['reminderDateTime'],
      Timestamp.fromDate(nextDose),
    );
    expect(db.records['reminders/vaccination_first_nextDose'], isNull);
    expect(db.records['pets/pet/vaccinations/first']!['status'], 'Completed');
  });

  test(
    'history requires a completed reminder and matching pet ownership',
    () async {
      db.records['reminders/standalone'] = {
        'petId': 'pet',
        'ownerId': 'owner',
        'type': 'Vet Appointment',
        'status': 'upcoming',
      };
      await expectLater(
        save(CareHistoryKind.visit, 'standalone'),
        throwsStateError,
      );
      await store.setReminderCompleted('standalone', true);
      await expectLater(
        save(CareHistoryKind.visit, 'standalone', owner: 'other'),
        throwsStateError,
      );
      expect(db.records['pets/pet/appointments/history_standalone'], isNull);
    },
  );

  test('untyped notes stay in the diary and medical notes are distinct', () {
    expect(isMedicalNote({'notes': 'Legacy diary entry'}), isFalse);
    expect(isMedicalNote({'entryKind': 'diary', 'mood': 'Calm'}), isFalse);
    expect(isMedicalNote({'entryKind': 'medical'}), isTrue);
  });

  test('unified clinical reminders create one completed record each', () async {
    for (final kind in CareHistoryKind.values) {
      final id = 'manual_${kind.name}';
      final entry = 'pets/pet/${kind.collection}/history_$id';
      db.records['reminders/$id'] = {
        'petId': 'pet',
        'ownerId': 'owner',
        'type': kind.reminderType,
        'status': 'upcoming',
        'eventDateTime': Timestamp.fromDate(date),
        'reminderDateTime': Timestamp.fromDate(
          date.subtract(const Duration(hours: 1)),
        ),
      };
      expect(db.records[entry], isNull);
      await store.setReminderCompleted(id, true);
      await save(kind, id);
      final record = {...db.records[entry]!};
      await save(kind, id);
      expect(db.records[entry], record);
      expect(record['status'], 'Completed');
      expect(record['clinic'], 'Clinic');
      expect(
        record[kind == CareHistoryKind.visit
            ? 'actualVisitDate'
            : 'actualVaccinationDate'],
        Timestamp.fromDate(date),
      );
    }
  });

  test('next-dose prefill preserves linked event time without using its early notification', () async {
    db.records['reminders/vaccination_first_nextDose'] = {
      'ownerId': 'owner',
      'petId': 'pet',
      'status': 'upcoming',
      'eventDateTime': Timestamp.fromDate(nextDose),
      'reminderDateTime': Timestamp.fromDate(
        nextDose.subtract(const Duration(hours: 1)),
      ),
    };
    expect(
      (await store.readScheduledNextDose(
        'owner',
        'pet',
        'first',
      ))?.isAtSameMomentAs(nextDose),
      isTrue,
    );
    expect(await store.readScheduledNextDose('other', 'pet', 'first'), isNull);
  });
}

// Minimal in-memory Firestore surface for testing the production store.
// The emulator policy tests separately exercise real access enforcement.
class _MemoryFirestore implements FirebaseFirestore {
  final records = <String, _Data>{};

  @override
  CollectionReference<_Data> collection(String path) => _Collection(this, path);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final tx = _Transaction();
    final result = await transactionHandler(tx);
    for (final mutation in tx.mutations) {
      await mutation();
    }
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collection implements CollectionReference<_Data> {
  _Collection(this.db, this.path);
  final _MemoryFirestore db;
  @override
  final String path;

  @override
  DocumentReference<_Data> doc([String? documentPath]) =>
      _Document(db, '$path/$documentPath');

  @override
  Query<_Data> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => _Query(db, path, field as String, isEqualTo);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Query implements Query<_Data> {
  _Query(this.db, this.path, this.field, this.value);
  final _MemoryFirestore db;
  final String path;
  final String field;
  final Object? value;

  @override
  Future<QuerySnapshot<_Data>> get([GetOptions? options]) async =>
      _QueryResult([
        for (final entry in db.records.entries)
          if (entry.key.startsWith('$path/') && entry.value[field] == value)
            _QueryDoc(_Document(db, entry.key), entry.value),
      ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueryResult implements QuerySnapshot<_Data> {
  _QueryResult(this.docs);
  @override
  final List<QueryDocumentSnapshot<_Data>> docs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Document implements DocumentReference<_Data> {
  _Document(this.db, this.path);
  final _MemoryFirestore db;
  @override
  final String path;
  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<_Data> collection(String collectionPath) =>
      _Collection(db, '$path/$collectionPath');

  @override
  Future<void> update(Map<Object, Object?> data) async {
    db.records[path]!.addAll(data.cast<String, dynamic>());
  }

  @override
  Future<void> set(_Data data, [SetOptions? options]) async {
    if (options != null) {
      db.records.putIfAbsent(path, () => {}).addAll(data);
    } else {
      db.records[path] = {...data};
    }
  }

  @override
  Future<void> delete() async => db.records.remove(path);

  @override
  Future<DocumentSnapshot<_Data>> get([GetOptions? options]) async =>
      _Snapshot<_Data>(this, db.records[path]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Snapshot<T extends Object?> implements DocumentSnapshot<T> {
  _Snapshot(this.reference, this._data);
  @override
  final DocumentReference<T> reference;
  final T? _data;

  @override
  String get id => reference.id;
  @override
  bool get exists => _data != null;
  @override
  T? data() => _data;
  @override
  dynamic get(Object field) => (_data as _Data)[field];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueryDoc extends _Snapshot<_Data>
    implements QueryDocumentSnapshot<_Data> {
  _QueryDoc(super.reference, super.data);

  @override
  _Data data() => super.data()!;
}

class _Transaction implements Transaction {
  final mutations = <Future<void> Function()>[];

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) => ref.get();

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    mutations.add(() => ref.set(data, options));
    return this;
  }

  @override
  Transaction update(
    DocumentReference<Object?> ref,
    Map<Object, Object?> data,
  ) {
    mutations.add(() => ref.update(data));
    return this;
  }

  @override
  Transaction delete(DocumentReference<Object?> ref) {
    mutations.add(ref.delete);
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
