import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'add_vaccination_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';

class VaccinationDetailsScreen extends StatelessWidget {
  final String petId;
  final String vaccinationId;
  final bool schedulingOnly;

  const VaccinationDetailsScreen({
    super.key,
    required this.petId,
    required this.vaccinationId,
    this.schedulingOnly = false,
  });

  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.blue;

  DocumentReference<Map<String, dynamic>> get vaccinationRef =>
      FirebaseFirestore.instance
          .collection('pets')
          .doc(petId)
          .collection('vaccinations')
          .doc(vaccinationId);

  DocumentReference<Map<String, dynamic>> get scheduledReminderRef =>
      FirebaseFirestore.instance
          .collection('reminders')
          .doc('vaccination_${vaccinationId}_scheduled');

  DocumentReference<Map<String, dynamic>> get nextDoseReminderRef =>
      FirebaseFirestore.instance
          .collection('reminders')
          .doc('vaccination_${vaccinationId}_nextDose');

  String formatDate(dynamic value) {
    if (value is! Timestamp) return '-';

    final date = value.toDate();

    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Widget detailRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: green, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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
  // MARK COMPLETED + REMOVE SCHEDULED REMINDER
  // =========================================================

  Future<void> markVaccinationCompleted(
    BuildContext context,
    Map<String, dynamic> record,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());

    final scheduledValue = record['vaccinationDate'];

    final scheduledDate = scheduledValue is Timestamp
        ? DateUtils.dateOnly(scheduledValue.toDate())
        : null;

    final defaultDate = scheduledDate != null &&
            !scheduledDate.isAfter(today) &&
            !scheduledDate.isBefore(DateTime(2000))
        ? scheduledDate
        : today;

    final actualDate = await showDatePicker(
      context: context,
      initialDate: defaultDate,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Select Actual Vaccination Date',
      confirmText: 'Confirm',
      cancelText: 'Cancel',
    );

    if (actualDate == null || !context.mounted) return;

    try {
      final db = FirebaseFirestore.instance;

      // Read the linked reminder before writing.
      final scheduledSnapshot = await scheduledReminderRef.get();

      final batch = db.batch();

      batch.update(vaccinationRef, {
        'status': 'Completed',
        'completedAt': FieldValue.serverTimestamp(),
        'actualVaccinationDate': Timestamp.fromDate(actualDate),
      });

      // The scheduled dose has already been administered.
      // Keep the next-dose reminder for future vaccination.
      if (scheduledSnapshot.exists) {
        batch.delete(scheduledReminderRef);
      }

      await batch.commit();

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Vaccination marked as completed!',
          ),
          backgroundColor: green,
        ),
      );
    } on FirebaseException catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to update vaccination: ${e.message ?? e.code}',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to update vaccination: $e'),
        ),
      );
    }
  }

  // =========================================================
  // DELETE VACCINATION + BOTH LINKED REMINDERS
  // =========================================================



Future<void> deleteVaccination(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete Vaccination?'),
      content: const Text(
        'Are you sure you want to delete this vaccination record '
        'and its linked reminders? This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: TextButton.styleFrom(
            foregroundColor: Colors.red,
          ),
          child: const Text('Delete'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  try {
    final db = FirebaseFirestore.instance;
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('User is not logged in.');
    }


    // Find existing reminders belonging to this user.
    final remindersSnapshot = await db
        .collection('reminders')
        .where('ownerId', isEqualTo: user.uid)
        .get(const GetOptions(source: Source.server));

    final linkedReminders = remindersSnapshot.docs.where((doc) {
      final data = doc.data();

      final matchesSource =
          data['sourceType'] == 'vaccination' &&
          data['sourceId'] == vaccinationId &&
          data['petId'] == petId;

      final matchesKnownId =
          doc.id == scheduledReminderRef.id ||
          doc.id == nextDoseReminderRef.id;

      return data['petId'] == petId &&
          (matchesSource || matchesKnownId);
    }).toList();


    final batch = db.batch();

    // Delete vaccination record.
    batch.delete(vaccinationRef);


    for (final reminder in linkedReminders) {
      batch.delete(reminder.reference);
    }

    // Commit all deletions atomically.
    await batch.commit();

    if (!context.mounted) return;

    Navigator.pop(context, true);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Vaccination and linked reminders deleted successfully!',
        ),
        backgroundColor: PawLinkStyle.midnight,
      ),
    );
  } on FirebaseException catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Delete failed: ${e.code} - ${e.message}',
        ),
        backgroundColor: Colors.red,
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Delete failed: $e'),
        backgroundColor: Colors.red,
      ),
    );
  }
}



  // =========================================================
  // UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.blue,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Vaccination Details',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: vaccinationRef.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load vaccination details.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: green),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(
              child: Text('Vaccination record not found.'),
            );
          }

          final record = snapshot.data!.data()!;

          final vaccineName =
              (record['vaccineName'] ?? '').toString();

          final clinic =
              (record['clinic'] ?? '').toString();
          final notes = (record['notes'] ?? '').toString();

          final vaccinationDate =
              formatDate(record['vaccinationDate']);

          final nextDueDate =
              formatDate(record['nextDueDate']);

          final actualVaccinationDate =
              formatDate(record['actualVaccinationDate']);

          final scheduledValue = record['vaccinationDate'];

          final scheduledDate = scheduledValue is Timestamp
              ? DateUtils.dateOnly(scheduledValue.toDate())
              : null;

          final today = DateUtils.dateOnly(DateTime.now());

          final bool isCompleted =
              record['status'] == 'Completed';

          final String status;
          final Color statusColor;

          if (isCompleted) {
            status = 'Completed';
            statusColor = PawLinkStyle.success;
          } else if (scheduledDate == null) {
            status = 'Not Scheduled';
            statusColor = Colors.grey;
          } else if (scheduledDate.isBefore(today)) {
            status = 'Overdue';
            statusColor = Colors.red;
          } else if (scheduledDate.isAtSameMomentAs(today)) {
            status = 'Due Today';
            statusColor = Colors.orange;
          } else {
            status = 'Upcoming';
            statusColor = Colors.orange;
          }

          return PawLinkScrollBody(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // HEADER
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: lightGreen,
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.health_and_safety_outlined,
                        color: green,
                        size: 45,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        vaccineName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: PawLinkStyle.cardRadius,
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            color: statusColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // DETAILS
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: PawLinkStyle.outline,
                    ),
                  ),
                  child: Column(
                    children: [
                      detailRow(
                        icon: Icons.vaccines_outlined,
                        label: 'Vaccine Name',
                        value: vaccineName,
                      ),
                      const Divider(),
                      detailRow(
                        icon: Icons.calendar_month_outlined,
                        label: 'Scheduled Date',
                        value: vaccinationDate,
                      ),

                      if (isCompleted) ...[
                        const Divider(),
                        detailRow(
                          icon: Icons.event_available_outlined,
                          label: 'Actual Vaccination Date',
                          value: actualVaccinationDate,
                        ),
                      ],

                      const Divider(),
                      detailRow(
                        icon: Icons.local_hospital_outlined,
                        label: 'Veterinary Clinic',
                        value: clinic,
                      ),
                      const Divider(),
                      detailRow(
                        icon: Icons.event_outlined,
                        label: 'Next Due Date',
                        value: nextDueDate,
                      ),
                      if (notes.isNotEmpty) ...[
                        const Divider(),
                        detailRow(
                          icon: Icons.notes_outlined,
                          label: 'Medical Notes',
                          value: notes,
                        ),
                      ],
                    ],
                  ),
                ),

                // MARK COMPLETED
                if (!isCompleted && !schedulingOnly) ...[
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          markVaccinationCompleted(context, record),
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Mark as Completed'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: green,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                const SizedBox(height: 25),

                // EDIT
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => AddVaccinationScreen(
                            petId: petId,
                            vaccinationId: vaccinationId,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Vaccination'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: green,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // DELETE
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: () => deleteVaccination(context),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete Vaccination'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
