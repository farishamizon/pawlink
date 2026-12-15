import '../theme/pawlink_style.dart';
import 'pet_portrait.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/care_history_store.dart';
import '../services/diary_photo_store.dart';
import 'diary_photo_view.dart';
import 'care_history_form.dart';
import 'vaccination_details_screen.dart';
import 'appointment_details_screen.dart';
import 'add_medical_note_screen.dart';
import 'medical_note_details_screen.dart';
import 'reminders_screen.dart';

class HealthRecordsScreen extends StatefulWidget {
  final String petId;
  final bool diaryOnly;

  const HealthRecordsScreen({
    super.key,
    required this.petId,
    this.diaryOnly = false,
  });

  @override
  State<HealthRecordsScreen> createState() => _HealthRecordsScreenState();
}

class _HealthRecordsScreenState extends State<HealthRecordsScreen> {
  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.blue;

  int selectedTab = 0;

  final List<String> tabs = [
    'Vaccinations',
    'Vet Visits',
    'Medical Notes',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,

      appBar: AppBar(
        backgroundColor: widget.diaryOnly ? PawLinkStyle.lavender : PawLinkStyle.blue,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.diaryOnly ? 'Pet Diary' : 'Health Records',
          style: const TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),

actions: [
if (!widget.diaryOnly) IconButton(
  tooltip: 'View Reminders',
  icon: const Icon(
    Icons.notifications_none_outlined,
    color: green,
    size: 26,
  ),
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const RemindersScreen(),
      ),
    );
  },
),

  IconButton(
    tooltip: widget.diaryOnly
        ? 'Add diary entry'
        : switch (selectedTab) {
            0 => 'Record vaccination',
            1 => 'Record vet visit',
            _ => 'Add medical note',
          },
    onPressed: () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => widget.diaryOnly || selectedTab == 2
              ? AddMedicalNoteScreen(
                  petId: widget.petId,
                  isMedical: !widget.diaryOnly,
                )
              : CareHistoryForm(
                  petId: widget.petId,
                  kind: selectedTab == 0
                      ? CareHistoryKind.vaccination
                      : CareHistoryKind.visit,
                ),
        ),
      );
    },
    icon: const Icon(
      Icons.add,
      color: green,
      size: 28,
    ),
  ),
],

      ),

      body: SafeArea(
        child: Column(
          children: [

            // PET HEADER
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('pets')
                  .doc(widget.petId)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Unable to load pet information.'),
                  );
                }

                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                if (!snapshot.data!.exists) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Pet not found.'),
                  );
                }

                final pet = snapshot.data!.data()!;
                final name = (pet['name'] ?? '').toString();
                final breed = (pet['breed'] ?? '').toString();
                final gender = (pet['gender'] ?? '').toString();

                return Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 15),
                  child: Row(
                    children: [
                      PetPortrait(
                        photoUrl: (pet['photoUrl'] ?? '').toString(),
                        size: 65,
                        background: lightGreen,
                        iconColor: green,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Icon(
                                  gender.toLowerCase() == 'female'
                                      ? Icons.female
                                      : Icons.male,
                                  color: gender.toLowerCase() == 'female'
                                      ? Colors.pink
                                      : Colors.blue,
                                  size: 18,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              breed,
                              style: TextStyle(
                                color: PawLinkStyle.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => Navigator.pop(context),
                              borderRadius: PawLinkStyle.cardRadius,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: lightGreen,
                                  borderRadius: PawLinkStyle.cardRadius,
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.pets, color: green, size: 13),
                                    SizedBox(width: 5),
                                    Text(
                                      'View Pet Profile',
                                      style: TextStyle(
                                        color: green,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SizedBox(width: 3),
                                    Icon(
                                      Icons.chevron_right,
                                      color: green,
                                      size: 14,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),



// TAB BAR
if (!widget.diaryOnly) Container(
  width: double.infinity,
  color: Colors.white,
  child: Row(
    children: List.generate(
      tabs.length,
      (index) => Expanded(
        child: _buildTab(
          index,
          tabs[index],
          _tabIcon(index),
        ),
      ),
    ),
  ),
),


            // CONTENT
            Expanded(
              child: widget.diaryOnly ? _medicalNotesPage() : IndexedStack(
                index: selectedTab,
                children: [
                  _vaccinationPage(),
                  _appointmentsPage(),
                  _medicalNotesPage(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _tabIcon(int index) {
    switch (index) {
      case 0:
        return Icons.health_and_safety_outlined;
      case 1:
        return Icons.medical_services_outlined;
      case 2:
        return Icons.description_outlined;
      default:
        return Icons.circle;
    }
  }

  Widget _buildTab(
    int index,
    String title,
    IconData icon,
  ) {
    final bool selected = selectedTab == index;

    return InkWell(
      onTap: () {
        setState(() {
          selectedTab = index;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 3,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? green : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
            Icon(
              icon,
              size: 16,
              color: selected ? green : Colors.grey,
            ),
            const SizedBox(width: 5),
            Text(
              title,
              style: TextStyle(
                color: selected ? green : Colors.grey.shade700,
                fontSize: 10,
                fontWeight:
                    selected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // VACCINATIONS
  // =========================================================

  Widget _vaccinationPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                color: green,
                size: 21,
              ),
              SizedBox(width: 8),
              Text(
                'Completed Vaccinations',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),



StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
  stream: FirebaseFirestore.instance
      .collection('pets')
      .doc(widget.petId)
      .collection('vaccinations')
      .orderBy('vaccinationDate', descending: true)
      .snapshots(),
  builder: (context, snapshot) {
    if (snapshot.hasError) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text('Unable to load vaccination records.'),
        ),
      );
    }

    if (!snapshot.hasData) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      );
    }

    final vaccinations = snapshot.data!.docs
        .where((record) => record.data()['status'] == 'Completed').toList();

    if (vaccinations.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 30),
          child: Text(
            'No completed vaccinations yet. Tap + to record one.',
            style: TextStyle(
              color: PawLinkStyle.secondaryText,
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    String formatTimestamp(dynamic value) {
      if (value is! Timestamp) return '-';

      final date = value.toDate();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];

      return '${date.day} ${months[date.month - 1]} ${date.year}';
    }

    return Column(
      children: [
        for (int i = 0; i < vaccinations.length; i++) ...[

InkWell(
  borderRadius: PawLinkStyle.cardRadius,
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => VaccinationDetailsScreen(
          petId: widget.petId,
          vaccinationId: vaccinations[i].id,
        ),
      ),
    );
  },

child: _VaccinationCard(
  vaccine: (vaccinations[i].data()['vaccineName'] ?? '').toString(),
  date: formatTimestamp(
    vaccinations[i].data()['actualVaccinationDate'] ?? vaccinations[i].data()['vaccinationDate'],
  ),
  clinic: (vaccinations[i].data()['clinic'] ?? '').toString(),
  nextDue: formatTimestamp(
    vaccinations[i].data()['nextDueDate'],
  ),
  nextDueDate: vaccinations[i].data()['nextDueDate'] is Timestamp
      ? (vaccinations[i].data()['nextDueDate'] as Timestamp).toDate()
      : null,
  vaccinationDate: vaccinations[i].data()['vaccinationDate'] is Timestamp
      ? (vaccinations[i].data()['vaccinationDate'] as Timestamp).toDate()
      : null,
      vaccinationStatus:
    (vaccinations[i].data()['status'] ?? 'Scheduled').toString(),
),

),
 // _VaccinationCard

          if (i < vaccinations.length - 1)
            const SizedBox(height: 10),
        ],
      ],
    );
  },
),


          const SizedBox(height: 18),

          // SET REMINDER
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: lightGreen,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: green.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.pets,
                    color: green,
                    size: 26,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Stay Protected!',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Keep your pet\'s vaccinations up to date for a healthy and happy life.',
                        style: TextStyle(
                          color: PawLinkStyle.secondaryText,
                          fontSize: 10,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),


OutlinedButton.icon(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const RemindersScreen(),
      ),
    );
  },
  icon: const Icon(

                    Icons.notifications_none,
                    size: 15,
                  ),
                  label: const Text(
                    'Set Reminder',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: green,
                    side: const BorderSide(
                      color: green,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // APPOINTMENTS
  // =========================================================



Widget _appointmentsPage() {
  return SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PageHeading(
          icon: Icons.medical_services_outlined,
          title: 'Vet Visits',
        ),
        const SizedBox(height: 14),

        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('pets')
              .doc(widget.petId)
              .collection('appointments')
              .orderBy('appointmentDate', descending: true)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: Text('Unable to load appointments.'),
                ),
              );
            }

            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: CircularProgressIndicator(color: green),
                ),
              );
            }

            final appointments = snapshot.data!.docs
                .where((record) => record.data()['status'] == 'Completed').toList();

            if (appointments.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: Text(
                      'No completed vet visits yet. Tap + to record one.',
                    style: TextStyle(
                      color: PawLinkStyle.secondaryText,
                      fontSize: 14,
                    ),
                  ),
                ),
              );
            }

            String formatAppointmentDate(Timestamp timestamp) {
              final date = timestamp.toDate();

              const months = [
                'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
              ];

              final hour = date.hour % 12 == 0
                  ? 12
                  : date.hour % 12;

              final minute =
                  date.minute.toString().padLeft(2, '0');

              final period =
                  date.hour >= 12 ? 'PM' : 'AM';

              return '${date.day} '
                  '${months[date.month - 1]} '
                  '${date.year} • '
                  '$hour:$minute $period';
            }

            return Column(
              children: [
                for (int i = 0; i < appointments.length; i++) ...[
                  Builder(
                    builder: (context) {
                      final data = appointments[i].data();

                      final type =
                          (data['appointmentType'] ?? 'Appointment')
                              .toString();

                      final clinic =
                          (data['clinic'] ?? '').toString();

                      final status =
                          (data['status'] ?? 'Scheduled')
                              .toString();

                      final appointmentTimestamp =
                          data['actualVisitDate'] ?? data['appointmentDate'];

                      final date = appointmentTimestamp is Timestamp
                          ? formatAppointmentDate(
                              appointmentTimestamp,
                            )
                          : '-';

                      final Color statusColor;

                      if (status == 'Completed') {
                        statusColor = PawLinkStyle.success;
                      } else if (status == 'Cancelled') {
                        statusColor = Colors.grey;
                      } else if (appointmentTimestamp is Timestamp &&
                          appointmentTimestamp
                              .toDate()
                              .isBefore(DateTime.now())) {
                        statusColor = Colors.red;
                      } else {
                        statusColor = Colors.orange;
                      }

                      final displayStatus =
                          status == 'Scheduled' &&
                                  appointmentTimestamp is Timestamp &&
                                  appointmentTimestamp
                                      .toDate()
                                      .isBefore(DateTime.now())
                              ? 'Overdue'
                              : status;


return InkWell(
  borderRadius: PawLinkStyle.cardRadius,
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AppointmentDetailsScreen(
          petId: widget.petId,
          appointmentId: appointments[i].id,
        ),
      ),
    );
  },
  child: _SimpleRecordCard(
    icon: Icons.medical_services_outlined,
    title: type,
    subtitle: clinic,
    date: date,
    status: displayStatus,
    statusColor: statusColor,
  ),
);

                    },
                  ),
                  if (i < appointments.length - 1)
                    const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ],
    ),
  );
}




  // =========================================================
  // MEDICAL NOTES
  // =========================================================


Widget _medicalNotesPage() {
  return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: FirebaseFirestore.instance
        .collection('pets')
        .doc(widget.petId)
        .collection('medicalNotes')
        .orderBy('entryDate', descending: true)
        .snapshots(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Text(widget.diaryOnly ? 'Unable to load diary entries.' : 'Unable to load medical notes.'),
        );
      }

      if (!snapshot.hasData) {
        return const Center(
          child: CircularProgressIndicator(),
        );
      }

      final entries = snapshot.data!.docs
          .where((entry) => isMedicalNote(entry.data()) != widget.diaryOnly).toList();
      // Group diary entries by date
final Map<DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
    groupedEntries = {};

for (final entry in entries) {
  final timestamp = entry.data()['entryDate'] as Timestamp?;
  if (timestamp == null) continue;

  final date = timestamp.toDate();

  // Remove time so entries from the same day share one date
  final day = DateTime(date.year, date.month, date.day);

  groupedEntries.putIfAbsent(day, () => []);
  groupedEntries[day]!.add(entry);
}

// Latest date first
final sortedDates = groupedEntries.keys.toList()
  ..sort((a, b) => b.compareTo(a));

// Earliest time first within each date
for (final dayEntries in groupedEntries.values) {
  dayEntries.sort((a, b) {
    final timeA = (a.data()['entryDate'] as Timestamp).toDate();
    final timeB = (b.data()['entryDate'] as Timestamp).toDate();
    return timeA.compareTo(timeB);
  });
}

      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _PageHeading(
            icon: Icons.menu_book_outlined,
            title: widget.diaryOnly ? 'Daily observations and memories' : 'Treatment and medical notes',
          ),
          const SizedBox(height: 16),

          if (entries.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  widget.diaryOnly ? 'No diary entries yet.' : 'No medical notes yet.',
                  style: TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 14,
                  ),
                ),
              ),
            ),

          ...sortedDates.map((day) {
  final dayEntries = groupedEntries[day]!;

  const months = [
    'January', 'February', 'March', 'April',
    'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December',
  ];

  final dayText =
      '${day.day} ${months[day.month - 1]} ${day.year}';

  return Card(
    margin: const EdgeInsets.only(bottom: 16),
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: PawLinkStyle.cardRadius,
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Date heading
          Row(
            children: [
              const Icon(
                Icons.calendar_month_outlined,
                color: PawLinkStyle.midnight,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dayText,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${dayEntries.length} ${dayEntries.length == 1 ? 'entry' : 'entries'}',
                style: const TextStyle(
                  fontSize: 11,
                  color: PawLinkStyle.secondaryText,
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Entries for this date
          ...dayEntries.asMap().entries.map((item) {
            final index = item.key;
            final entry = item.value;
            final data = entry.data();

            final title =
                (data['title'] as String?) ?? 'Untitled Entry';
            final notes = (data['notes'] as String?) ?? '';
            final photos = widget.diaryOnly && data['photoDeleting'] != true
                ? DiaryPhotoStore.paths(data, 'photoPaths', widget.petId, entry.id)
                : <String>[];

            final timestamp = data['entryDate'] as Timestamp;
            final time = TimeOfDay.fromDateTime(
              timestamp.toDate(),
            ).format(context);

            return InkWell(
  borderRadius: PawLinkStyle.cardRadius,
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MedicalNoteDetailsScreen(
          petId: widget.petId,
          noteId: entry.id,
          isMedical: !widget.diaryOnly,
        ),
      ),
    );
  },
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
                if (index > 0) ...[
                  const Divider(height: 24),
                ],

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.access_time_outlined,
                      color: PawLinkStyle.midnight,
                      size: 18,
                    ),
                    const SizedBox(width: 10),

                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            time,
                            style: const TextStyle(
                              color: PawLinkStyle.midnight,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            notes,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                            ),
                          ),

                          if (widget.diaryOnly) ...[
                            DiaryObservationTags(entry: data),
                            if (data['photoDeleting'] == true)
                              const Text('Deletion unfinished')
                            else if (DiaryPhotoStore.paths(data, 'pendingPhotoPaths', widget.petId, entry.id).isNotEmpty)
                              const Text('Photo upload unfinished'),
                          ],
                        ],
                      ),
                    ),

                    if (photos.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: DiaryPhotoView(
                          key: ValueKey(photos.first),
                          path: photos.first,
                          size: 56,
                        ),
                      ),
                    const Icon(
                      Icons.chevron_right,
                      color: PawLinkStyle.secondaryText,
                    ),
                  ],
                ),
                           ],
            ),
          );
          }),
        ],
      ),
    ),
  );
}),
        ],
      );
    },
  );
}


}


// =============================================================
// VACCINATION CARD
// =============================================================

class _VaccinationCard extends StatelessWidget {
  final String vaccine;
  final String date;
  final String clinic;
  final String nextDue;
  final DateTime? nextDueDate;
  final DateTime? vaccinationDate;
  final String vaccinationStatus;

  const _VaccinationCard({
  required this.vaccine,
  required this.date,
  required this.clinic,
  required this.nextDue,
  required this.nextDueDate,
  required this.vaccinationDate,
  required this.vaccinationStatus,
});

  @override
  Widget build(BuildContext context) {
    const green = PawLinkStyle.midnight;


final today = DateUtils.dateOnly(DateTime.now());

final vaccinatedOn = vaccinationDate == null
    ? null
    : DateUtils.dateOnly(vaccinationDate!);

final due = nextDueDate == null
    ? null
    : DateUtils.dateOnly(nextDueDate!);


final bool isCompleted = vaccinationStatus == 'Completed';

final String status;
final Color statusColor;
final Color statusBackground;
final IconData statusIcon;

if (isCompleted) {
  status = 'Completed';
  statusColor = PawLinkStyle.success;
  statusBackground = PawLinkStyle.blue;
  statusIcon = Icons.check_circle;
} else if (vaccinatedOn == null) {
  status = 'Not Scheduled';
  statusColor = Colors.grey;
  statusBackground = Colors.grey.shade100;
  statusIcon = Icons.help_outline;
} else if (vaccinatedOn.isBefore(today)) {
  status = 'Overdue';
  statusColor = Colors.red.shade700;
  statusBackground = Colors.red.shade50;
  statusIcon = Icons.warning_amber_rounded;
} else if (vaccinatedOn.isAtSameMomentAs(today)) {
  status = 'Due Today';
  statusColor = Colors.orange.shade800;
  statusBackground = Colors.orange.shade50;
  statusIcon = Icons.schedule;
} else {
  status = 'Upcoming';
  statusColor = Colors.orange.shade800;
  statusBackground = Colors.orange.shade50;
  statusIcon = Icons.event_available_outlined;
}


// Status of the next dose
final String nextDoseStatus;

if (due == null) {
  nextDoseStatus = 'Not Scheduled';
} else if (due.isBefore(today)) {
  nextDoseStatus = 'Overdue';
} else if (due.isAtSameMomentAs(today)) {
  nextDoseStatus = 'Due Today';
} else {
  nextDoseStatus = 'Next Scheduled';
}

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(
          color: PawLinkStyle.outline,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              color: PawLinkStyle.blue,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.health_and_safety_outlined,
              color: green,
              size: 23,
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vaccine,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 5),

                Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 12,
                      color: PawLinkStyle.secondaryText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      date,
                      style: TextStyle(
                        color: PawLinkStyle.secondaryText,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 5),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: PawLinkStyle.blue,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    clinic,
                    style: const TextStyle(
                      color: green,
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [

Container(
  padding: const EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 4,
  ),
  decoration: BoxDecoration(
    color: statusBackground,
    borderRadius: PawLinkStyle.cardRadius,
  ),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        statusIcon,
        size: 11,
        color: statusColor,
      ),
      const SizedBox(width: 3),
      Text(
        status,
        style: TextStyle(
          color: statusColor,
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  ),
),


              const SizedBox(height: 7),


Text(
  nextDoseStatus,
  style: TextStyle(
    color: PawLinkStyle.secondaryText,
    fontSize: 9,
  ),
),


              const SizedBox(height: 2),

              Text(
                nextDue,
                style: const TextStyle(
                  color: green,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(width: 5),

          const Icon(
            Icons.chevron_right,
            color: PawLinkStyle.secondaryText,
            size: 19,
          ),
        ],
      ),
    );
  }
}


// =============================================================
// OTHER TAB RECORD CARD
// =============================================================

class _SimpleRecordCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String date;
  final String status;
  final Color statusColor;

  const _SimpleRecordCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.status,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(
          color: PawLinkStyle.outline,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: statusColor,
              size: 22,
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  subtitle,
                  style: TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),

                const SizedBox(height: 7),

                Text(
                  date,
                  style: TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.08),
              borderRadius: PawLinkStyle.cardRadius,
            ),
            child: Text(
              status,
              style: TextStyle(
                color: statusColor,
                fontSize: 9,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PageHeading extends StatelessWidget {
  final IconData icon;
  final String title;

  const _PageHeading({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          color: PawLinkStyle.midnight,
          size: 21,
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
