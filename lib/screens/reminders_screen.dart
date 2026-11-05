
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'add_reminder_screen.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  static const Color green = Color(0xFF0F9D58);
  static const Color lightGreen = Color(0xFFF0FAF4);

  int selectedFilter = 0;
  bool isProcessing = false;

  final List<String> filters = [
    'Upcoming',
    'Completed',
  ];

  String _formatDate(DateTime date) {
    const months = [
      'January', 'February', 'March', 'April',
      'May', 'June', 'July', 'August',
      'September', 'October', 'November', 'December',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String _formatTime(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  String _getDueText(DateTime reminderDate, bool completed) {
    if (completed) return 'Completed';

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDate = DateTime(
      reminderDate.year,
      reminderDate.month,
      reminderDate.day,
    );

    final days = dueDate.difference(today).inDays;

    if (reminderDate.isBefore(now)) return 'Overdue';
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';

    return '$days days left';
  }

  IconData _getReminderIcon(String type) {
    switch (type) {
      case 'Vaccination':
        return Icons.vaccines_outlined;
      case 'Vet Appointment':
        return Icons.medical_services_outlined;
      case 'Medication':
        return Icons.medication_outlined;
      case 'Grooming':
        return Icons.content_cut_outlined;
      default:
        return Icons.notifications_active_outlined;
    }
  }

  Color _getReminderColor(String type) {
    switch (type) {
      case 'Vaccination':
        return green;
      case 'Vet Appointment':
        return Colors.blue;
      case 'Medication':
        return Colors.purple;
      case 'Grooming':
        return Colors.orange;
      default:
        return green;
    }
  }

  Future<void> _openAddReminder() async {
    if (isProcessing) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const AddReminderScreen(),
      ),
    );
  }

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : green,
      ),
    );
  }

  // =========================================================
  // MARK COMPLETED / UPCOMING
  // =========================================================

  Future<void> _updateReminderStatus({
    required String reminderId,
    required String currentStatus,
    required Map<String, dynamic> reminderData,
  }) async {
    if (isProcessing) return;

    final newStatus =
        currentStatus == 'completed' ? 'upcoming' : 'completed';

    final isScheduledVaccination =
        reminderData['sourceType'] == 'vaccination' &&
        reminderData['sourceSlot'] == 'scheduled' &&
        reminderData['sourceId'] is String &&
        reminderData['petId'] is String;


final isLinkedAppointment =
    reminderData['sourceType'] == 'appointment' &&
    reminderData['sourceId'] is String &&
    reminderData['petId'] is String;


    DateTime? actualDate;

    if (isScheduledVaccination && newStatus == 'completed') {
      final today = DateUtils.dateOnly(DateTime.now());

      actualDate = await showDatePicker(
        context: context,
        initialDate: today,
        firstDate: DateTime(2000),
        lastDate: today,
        helpText: 'Select Actual Vaccination Date',
        confirmText: 'Confirm',
        cancelText: 'Cancel',
      );

      if (actualDate == null || !mounted) return;
    }

    if (!mounted) return;

    final actionText = newStatus == 'completed'
        ? 'Mark as Completed'
        : 'Mark as Upcoming';

    final String confirmationMessage;


if (isScheduledVaccination) {
  confirmationMessage = newStatus == 'completed'
      ? 'Confirm that this vaccination was administered '
          'on the selected date? The vaccination record '
          'in Health Records will also be updated.'
      : 'Undo this vaccination completion? '
          'The vaccination record in Health Records '
          'will return to Scheduled.';
} else if (isLinkedAppointment) {
  confirmationMessage = newStatus == 'completed'
      ? 'Mark this appointment as completed? '
          'The appointment in Health Records will also be updated.'
      : 'Move this appointment back to Scheduled? '
          'The appointment in Health Records will also be updated.';
} else {
  confirmationMessage = newStatus == 'completed'
      ? 'Are you sure you want to mark this reminder as completed?'
      : 'Move this reminder back to Upcoming?';
}

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(actionText),
          content: Text(confirmationMessage),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text(
                'Confirm',
                style: TextStyle(color: green),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      isProcessing = true;
    });

    try {
      final db = FirebaseFirestore.instance;

      final reminderRef =
          db.collection('reminders').doc(reminderId);

      if (isScheduledVaccination) {
        final petId = reminderData['petId'] as String;
        final vaccinationId =
            reminderData['sourceId'] as String;

        final vaccinationRef = db
            .collection('pets')
            .doc(petId)
            .collection('vaccinations')
            .doc(vaccinationId);

        final vaccinationSnapshot =
            await vaccinationRef.get();

        if (!vaccinationSnapshot.exists) {
          throw StateError(
            'Linked vaccination record no longer exists.',
          );
        }

        final batch = db.batch();

        batch.update(reminderRef, {
          'status': newStatus,
        });

        if (newStatus == 'completed') {
          batch.update(vaccinationRef, {
            'status': 'Completed',
            'completedAt': FieldValue.serverTimestamp(),
            'actualVaccinationDate':
                Timestamp.fromDate(actualDate!),
          });
        } else {
          batch.update(vaccinationRef, {
            'status': 'Scheduled',
            'completedAt': FieldValue.delete(),
            'actualVaccinationDate': FieldValue.delete(),
          });
        }

        await batch.commit();

        _showMessage(
          'Vaccination and reminder updated successfully!',
        );

      } else if (isLinkedAppointment) {
        final petId = reminderData['petId'] as String;
        final appointmentId = reminderData['sourceId'] as String;

        final appointmentRef = db
            .collection('pets')
            .doc(petId)
            .collection('appointments')
            .doc(appointmentId);

        final appointmentSnapshot = await appointmentRef.get(
          const GetOptions(source: Source.server),
        );

        if (!appointmentSnapshot.exists) {
          throw StateError(
            'Linked appointment record no longer exists.',
          );
        }

        final appointmentStatus =
            (appointmentSnapshot.data()?['status'] ?? '').toString();

        if (appointmentStatus == 'Cancelled') {
          throw StateError(
            'Cancelled appointments cannot be updated from Reminders.',
          );
        }

        final batch = db.batch();

        batch.update(reminderRef, {
          'status': newStatus,
        });

        if (newStatus == 'completed') {
          batch.update(appointmentRef, {
            'status': 'Completed',
            'completedAt': FieldValue.serverTimestamp(),
          });
        } else {
          batch.update(appointmentRef, {
            'status': 'Scheduled',
            'completedAt': FieldValue.delete(),
          });
        }

        await batch.commit();

        _showMessage(
          'Appointment and reminder updated successfully!',
        );
      } else {
        // Manual and next-dose reminders update independently.
        await reminderRef.update({
          'status': newStatus,
        });

        _showMessage(
          newStatus == 'completed'
              ? 'Reminder marked as completed!'
              : 'Reminder moved back to Upcoming!',
        );
      }

    } on FirebaseException catch (e) {
      _showMessage(
        'Failed to update reminder: ${e.message ?? e.code}',
        error: true,
      );
    } catch (e) {
      _showMessage(
        'Unable to update reminder: $e',
        error: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  // =========================================================
  // DELETE REMINDER
  // =========================================================

  Future<void> _deleteReminder({
    required String reminderId,
    required String reminderTitle,
    required Map<String, dynamic> reminderData,
  }) async {
    if (isProcessing) return;

    final linkedToHealthRecord =
        reminderData['sourceType'] == 'vaccination' ||
        reminderData['sourceType'] == 'appointment';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Reminder'),
          content: Text(
            'Are you sure you want to delete '
            '"$reminderTitle"? '
            '${linkedToHealthRecord ? 'The linked Health Records entry will be kept. ' : ''}'
            'This action cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text(
                'Delete',
                style: TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      isProcessing = true;
    });

    try {
      await FirebaseFirestore.instance
          .collection('reminders')
          .doc(reminderId)
          .delete();

      _showMessage('Reminder deleted successfully!');
    } on FirebaseException catch (e) {
      _showMessage(
        'Failed to delete reminder: ${e.message ?? e.code}',
        error: true,
      );
    } catch (e) {
      _showMessage(
        'Unable to delete reminder: $e',
        error: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  // =========================================================
  // THREE-DOT ACTION MENU
  // =========================================================

  Widget _reminderActionMenu({
    required String reminderId,
    required String reminderTitle,
    required String status,
    required Map<String, dynamic> reminderData,
  }) {
    return PopupMenuButton<String>(
      enabled: !isProcessing,
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.more_vert,
        size: 20,
        color: Colors.grey.shade500,
      ),
      onSelected: (value) {
        if (value == 'status') {
          _updateReminderStatus(
            reminderId: reminderId,
            currentStatus: status,
            reminderData: reminderData,
          );
        } else if (value == 'delete') {
          _deleteReminder(
            reminderId: reminderId,
            reminderTitle: reminderTitle,
            reminderData: reminderData,
          );
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: 'status',
          child: Row(
            children: [
              Icon(
                status == 'completed'
                    ? Icons.undo
                    : Icons.check_circle_outline,
                size: 20,
                color: green,
              ),
              const SizedBox(width: 10),
              Text(
                status == 'completed'
                    ? 'Mark as Upcoming'
                    : 'Mark as Completed',
              ),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'delete',
          child: Row(
            children: [
              Icon(
                Icons.delete_outline,
                size: 20,
                color: Colors.red,
              ),
              SizedBox(width: 10),
              Text(
                'Delete',
                style: TextStyle(color: Colors.red),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================
  // REMINDERS SCREEN
  // =========================================================

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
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
          'Reminders',
          style: TextStyle(
            color: Color(0xFF222222),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            onPressed: isProcessing ? null : _openAddReminder,
            icon: const Icon(
              Icons.add_circle_outline,
              color: green,
              size: 28,
            ),
          ),
        ],
      ),

      body: user == null
          ? const Center(
              child: Text(
                'Please log in to view reminders.',
                style: TextStyle(color: Colors.grey),
              ),
            )
          : SafeArea(
              child: Column(
                children: [
                  // HEADER
                  Container(
                    width: double.infinity,
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(
                      20, 8, 20, 18,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(17),
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Row(
                        children: [
                          CircleAvatar(
                            radius: 25,
                            backgroundColor: Colors.white,
                            child: Icon(
                              Icons.notifications_active_outlined,
                              color: green,
                              size: 27,
                            ),
                          ),
                          SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Never miss important care',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Keep track of vaccinations, vet visits and other pet care.',
                                  style: TextStyle(
                                    color: Colors.grey,
                                    fontSize: 11,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // UPCOMING / COMPLETED FILTER
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(
                      20, 0, 20, 15,
                    ),
                    child: Row(
                      children: List.generate(
                        filters.length,
                        (index) {
                          final selected =
                              selectedFilter == index;

                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: index == 0 ? 6 : 0,
                                left: index == 1 ? 6 : 0,
                              ),
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    selectedFilter = index;
                                  });
                                },
                                borderRadius:
                                    BorderRadius.circular(12),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? green
                                        : const Color(0xFFF5F5F5),
                                    borderRadius:
                                        BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    filters[index],
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: selected
                                          ? Colors.white
                                          : Colors.grey.shade600,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // FIRESTORE REMINDERS
                  Expanded(
                    child: StreamBuilder<
                        QuerySnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('reminders')
                          .where('ownerId', isEqualTo: user.uid)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text(
                                'Unable to load reminders. Please try again.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.red,
                                ),
                              ),
                            ),
                          );
                        }

                        if (!snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: green,
                            ),
                          );
                        }

                        final reminders =
                            snapshot.data!.docs.where((doc) {
                          final status =
                              (doc.data()['status'] ?? 'upcoming')
                                  .toString();

                          if (selectedFilter == 0) {
                            return status == 'upcoming';
                          }

                          return status == 'completed';
                        }).toList();

                        reminders.sort((a, b) {
                          final aTimestamp =
                              a.data()['reminderDateTime'];
                          final bTimestamp =
                              b.data()['reminderDateTime'];

                          if (aTimestamp is! Timestamp ||
                              bTimestamp is! Timestamp) {
                            return 0;
                          }

                          final aDate = aTimestamp.toDate();
                          final bDate = bTimestamp.toDate();

                          if (selectedFilter == 0) {
                            return aDate.compareTo(bDate);
                          }

                          return bDate.compareTo(aDate);
                        });

                        if (reminders.isEmpty) {
                          return _emptyState();
                        }

                        return ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            20, 20, 20, 100,
                          ),
                          itemCount: reminders.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 14,
                                ),
                                child: Text(
                                  selectedFilter == 0
                                      ? 'Upcoming'
                                      : 'Completed',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              );
                            }

                            final reminder =
                                reminders[index - 1];
                            final data = reminder.data();

                            final title =
                                (data['title'] ??
                                        'Untitled Reminder')
                                    .toString();

                            final petName =
                                (data['petName'] ??
                                        'Unknown Pet')
                                    .toString();

                            final type =
                                (data['type'] ?? 'Other')
                                    .toString();

                            final timestamp =
                                data['reminderDateTime'];

                            final reminderDate =
                                timestamp is Timestamp
                                    ? timestamp.toDate()
                                    : DateTime.now();

                            final status =
                                (data['status'] ?? 'upcoming')
                                    .toString();

                            final completed =
                                status == 'completed';

                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: 12,
                              ),
                              child: _ReminderCard(
                                icon: _getReminderIcon(type),
                                iconColor:
                                    _getReminderColor(type),
                                title: title,
                                petName: petName,
                                date: _formatDate(reminderDate),
                                time: _formatTime(reminderDate),
                                dueText: _getDueText(
                                  reminderDate,
                                  completed,
                                ),
                                category: type,
                                completed: completed,
                                actionMenu:
                                    _reminderActionMenu(
                                  reminderId: reminder.id,
                                  reminderTitle: title,
                                  status: status,
                                  reminderData: data,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

      floatingActionButton: user == null
          ? null
          : FloatingActionButton.extended(
              onPressed:
                  isProcessing ? null : _openAddReminder,
              backgroundColor: green,
              icon: const Icon(
                Icons.add,
                color: Colors.white,
              ),
              label: const Text(
                'Add Reminder',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
    );
  }

  // =========================================================
  // EMPTY STATE
  // =========================================================

  Widget _emptyState() {
    final completed = selectedFilter == 1;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 85,
              height: 85,
              decoration: const BoxDecoration(
                color: lightGreen,
                shape: BoxShape.circle,
              ),
              child: Icon(
                completed
                    ? Icons.check_circle_outline
                    : Icons.notifications_none_outlined,
                size: 42,
                color: green,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              completed
                  ? 'No Completed Reminders'
                  : 'No Upcoming Reminders',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              completed
                  ? 'Completed reminders will appear here.'
                  : 'Add a reminder to keep track of your pet care schedule.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================
// REMINDER CARD
// =========================================================

class _ReminderCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String petName;
  final String date;
  final String time;
  final String dueText;
  final String category;
  final bool completed;
  final Widget actionMenu;

  const _ReminderCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.petName,
    required this.date,
    required this.time,
    required this.dueText,
    required this.category,
    required this.completed,
    required this.actionMenu,
  });

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF0F9D58);

    final overdue = dueText == 'Overdue';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: iconColor,
              size: 23,
            ),
          ),

          const SizedBox(width: 13),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          decoration: completed
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    actionMenu,
                  ],
                ),

                Text(
                  petName,
                  style: const TextStyle(
                    color: green,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 9),

                Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 14,
                      color: Colors.grey.shade500,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        date,
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 5),

                Row(
                  children: [
                    Icon(
                      Icons.access_time,
                      size: 14,
                      color: Colors.grey.shade500,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      time,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color:
                            iconColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Text(
                        category,
                        style: TextStyle(
                          color: iconColor,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                    const Spacer(),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: completed
                            ? const Color(0xFFF0FAF4)
                            : overdue
                                ? const Color(0xFFFFEEEE)
                                : const Color(0xFFFFF5E8),
                        borderRadius:
                            BorderRadius.circular(15),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            completed
                                ? Icons.check_circle
                                : overdue
                                    ? Icons.warning_amber_rounded
                                    : Icons.notifications_none,
                            size: 12,
                            color: completed
                                ? green
                                : overdue
                                    ? Colors.red
                                    : Colors.orange,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dueText,
                            style: TextStyle(
                              color: completed
                                  ? green
                                  : overdue
                                      ? Colors.red
                                      : Colors.orange,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
