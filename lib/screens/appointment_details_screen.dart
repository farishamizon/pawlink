import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'add_appointment_screen.dart';

class AppointmentDetailsScreen extends StatelessWidget {
  final String petId;
  final String appointmentId;
  final bool schedulingOnly;

  const AppointmentDetailsScreen({
    super.key,
    required this.petId,
    required this.appointmentId,
    this.schedulingOnly = false,
  });

  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.apricot;

  String formatDateTime(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '${date.day} ${months[date.month - 1]} '
        '${date.year} • $hour:$minute $period';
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
          const SizedBox(width: 2),
          Icon(icon, color: green, size: 21),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  value,
                  style: const TextStyle(
                    color: PawLinkStyle.primaryText,
                    fontSize: 14,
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


Future<void> completeAppointment(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Complete Appointment?'),
      content: const Text(
        'Confirm that this appointment has been completed.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Back'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Confirm'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  try {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('Please log in again.');
    }

    final db = FirebaseFirestore.instance;

    final appointmentRef = db
        .collection('pets')
        .doc(petId)
        .collection('appointments')
        .doc(appointmentId);

    final reminderRef = db
        .collection('reminders')
        .doc('appointment_$appointmentId');

    final reminderSnapshot = await reminderRef.get(
      const GetOptions(source: Source.server),
    );

    if (reminderSnapshot.exists &&
        reminderSnapshot.data()?['ownerId'] != user.uid) {
      throw Exception('Reminder ownership mismatch.');
    }

    final batch = db.batch();

    batch.update(appointmentRef, {
      'status': 'Completed',
      'completedAt': FieldValue.serverTimestamp(),
    });

    if (reminderSnapshot.exists) {
      batch.update(reminderRef, {
        'status': 'completed',
      });
    }

    await batch.commit();

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Appointment and reminder marked as completed!',
        ),
        backgroundColor: green,
      ),
    );
  } on FirebaseException catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to complete appointment: ${e.message ?? e.code}',
        ),
        backgroundColor: Colors.red,
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
  SnackBar(
    content: Text('Failed to complete appointment: $e'),
    backgroundColor: Colors.red,
  ),
);
  }
}


Future<void> cancelAppointment(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Cancel Appointment?'),
      content: const Text(
        'This appointment will be marked as cancelled. '
        'Its linked reminder will be checked separately.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Back'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Cancel Appointment'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  try {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('Please log in again.');
    }

    final db = FirebaseFirestore.instance;

    final appointmentRef = db
        .collection('pets')
        .doc(petId)
        .collection('appointments')
        .doc(appointmentId);


    // Find existing reminders owned by the current user.
    final remindersSnapshot = await db
        .collection('reminders')
        .where('ownerId', isEqualTo: user.uid)
        .get(const GetOptions(source: Source.server));

    final linkedReminders = remindersSnapshot.docs.where((doc) {
      final data = doc.data();

      final matchesSource =
          data['sourceType'] == 'appointment' &&
          data['sourceId'] == appointmentId &&
          data['petId'] == petId;

      final matchesKnownId =
          doc.id == 'appointment_$appointmentId';

      return data['petId'] == petId &&
          (matchesSource || matchesKnownId);
    }).toList();


    final batch = db.batch();

batch.update(appointmentRef, {
  'status': 'Cancelled',
  'cancelledAt': FieldValue.serverTimestamp(),
});

for (final reminder in linkedReminders) {
  batch.delete(reminder.reference);
}

await batch.commit();

if (!context.mounted) return;

ScaffoldMessenger.of(context).showSnackBar(
  const SnackBar(
    content: Text(
      'Appointment cancelled and linked reminder removed!',
    ),
    backgroundColor: green,
  ),
);

  } on FirebaseException catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to cancel appointment: ${e.code} - ${e.message}',
        ),
        backgroundColor: Colors.red,
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Failed to cancel appointment: $e'),
        backgroundColor: Colors.red,
      ),
    );
  }
}


Future<void> deleteAppointment(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete Appointment?'),
      content: const Text(
        'This appointment and its linked reminders will be '
        'permanently deleted. This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Back'),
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
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Please log in again.');
    }

    final db = FirebaseFirestore.instance;

    final petSnapshot = await db
        .collection('pets')
        .doc(petId)
        .get(const GetOptions(source: Source.server));

    if (!petSnapshot.exists ||
        petSnapshot.data()?['ownerId'] != user.uid) {
      throw StateError('Pet not found or access denied.');
    }

    final appointmentRef = db
        .collection('pets')
        .doc(petId)
        .collection('appointments')
        .doc(appointmentId);

    final appointmentSnapshot = await appointmentRef.get(
      const GetOptions(source: Source.server),
    );

    if (!appointmentSnapshot.exists) {
      throw StateError('Appointment not found.');
    }

    final remindersSnapshot = await db
        .collection('reminders')
        .where('ownerId', isEqualTo: user.uid)
        .get(const GetOptions(source: Source.server));

    final linkedReminders = remindersSnapshot.docs.where((doc) {
      final data = doc.data();

      return data['petId'] == petId &&
          ((data['sourceType'] == 'appointment' &&
                data['sourceId'] == appointmentId) ||
              doc.id == 'appointment_$appointmentId');
    }).toList();

    final batch = db.batch();

    batch.delete(appointmentRef);

    for (final reminder in linkedReminders) {
      batch.delete(reminder.reference);
    }

    await batch.commit();

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Appointment deleted successfully!'),
        backgroundColor: green,
      ),
    );

    Navigator.pop(context, true);
  } on FirebaseException catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to delete appointment: ${e.message ?? e.code}',
        ),
        backgroundColor: Colors.red,
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Failed to delete appointment: $e'),
        backgroundColor: Colors.red,
      ),
    );
  }
}


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.apricot,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Appointment Details',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('pets')
            .doc(petId)
            .collection('appointments')
            .doc(appointmentId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load appointment.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: green),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(
              child: Text('Appointment not found.'),
            );
          }

          final data = snapshot.data!.data()!;

          final type =
              (data['appointmentType'] ?? 'Appointment').toString();
          final clinic = (data['clinic'] ?? '').toString();
          final notes = (data['notes'] ?? '').toString();
          final status = (data['status'] ?? 'Scheduled').toString();

          final dateValue = data['actualVisitDate'] ?? data['appointmentDate'];
          final appointmentDate = dateValue is Timestamp
              ? dateValue.toDate()
              : null;

          final displayStatus =
              status == 'Scheduled' &&
                      appointmentDate != null &&
                      appointmentDate.isBefore(DateTime.now())
                  ? 'Overdue'
                  : status;

          final statusColor = displayStatus == 'Completed'
              ? green
              : displayStatus == 'Cancelled'
                  ? Colors.grey
                  : displayStatus == 'Overdue'
                      ? Colors.red
                      : Colors.orange;

          return PawLinkScrollBody(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                        Icons.medical_services_outlined,
                        color: green,
                        size: 40,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        type,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.10),
                          borderRadius: PawLinkStyle.cardRadius,
                        ),
                        child: Text(
                          displayStatus,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: PawLinkStyle.cardRadius,
                    border: Border.all(
                      color: PawLinkStyle.outline,
                    ),
                  ),
                  child: Column(
                    children: [
                      detailRow(
                        icon: Icons.calendar_month_outlined,
                        label: 'Appointment Date & Time',
                        value: appointmentDate == null
                            ? '-'
                            : formatDateTime(appointmentDate),
                      ),
                      const Divider(),
                      detailRow(
                        icon: Icons.local_hospital_outlined,
                        label: 'Veterinary Clinic',
                        value: clinic.isEmpty ? '-' : clinic,
                      ),
                      const Divider(),
                      detailRow(
                        icon: Icons.notes_outlined,
                        label: 'Notes',
                        value: notes.isEmpty ? 'No notes added.' : notes,
                      ),
                    ],
                  ),
                ),

const SizedBox(height: 24),

if (status == 'Scheduled') ...[

SizedBox(
  width: double.infinity,
  height: 50,
  child: OutlinedButton.icon(
    onPressed: () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AddAppointmentScreen(
            petId: petId,
            appointmentId: appointmentId,
          ),
        ),
      );
    },
    icon: const Icon(Icons.edit_outlined),
    label: const Text('Edit Appointment'),
    style: OutlinedButton.styleFrom(
      foregroundColor: green,
      side: const BorderSide(color: green),
      shape: RoundedRectangleBorder(
        borderRadius: PawLinkStyle.cardRadius,
      ),
    ),
  ),
),

const SizedBox(height: 12),

  if (!schedulingOnly)
  SizedBox(
    width: double.infinity,
    height: 50,
    child: ElevatedButton.icon(
      onPressed: () => completeAppointment(context),
      icon: const Icon(Icons.check_circle_outline),
      label: const Text('Mark as Completed'),
      style: ElevatedButton.styleFrom(
        backgroundColor: green,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: PawLinkStyle.cardRadius,
        ),
      ),
    ),
  ),

  const SizedBox(height: 12),

  SizedBox(
    width: double.infinity,
    height: 50,
    child: OutlinedButton.icon(
      onPressed: () => cancelAppointment(context),
      icon: const Icon(Icons.cancel_outlined),
      label: const Text('Cancel Appointment'),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.red.shade700,
        side: BorderSide(color: Colors.red.shade300),
        shape: RoundedRectangleBorder(
          borderRadius: PawLinkStyle.cardRadius,
        ),
      ),
    ),
  ),
],


const SizedBox(height: 12),

SizedBox(
  width: double.infinity,
  height: 50,
  child: OutlinedButton.icon(
    onPressed: () => deleteAppointment(context),
    icon: const Icon(Icons.delete_outline),
    label: const Text('Delete Appointment'),
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.red.shade700,
      side: BorderSide(color: Colors.red.shade300),
      shape: RoundedRectangleBorder(
        borderRadius: PawLinkStyle.cardRadius,
      ),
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
