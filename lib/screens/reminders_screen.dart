import '../theme/pawlink_style.dart';
import 'dart:async';


import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/care_history_store.dart';
import '../services/reminder_timing.dart';
import 'add_reminder_screen.dart';
import 'appointment_details_screen.dart';
import 'care_history_form.dart';
import 'vaccination_details_screen.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.apricot;

  int selectedFilter = 0;
  bool isProcessing = false;

  final List<String> filters = [
    'Upcoming',
    'Overdue',
    'Completed',
    'Cancelled',
  ];

  late final Timer _dueClock;

  @override
  void initState() {
    super.initState();
    _dueClock = Timer.periodic(const Duration(minutes: 1), (_) {
      setState(() {});
    });
  }

  @override
  void dispose() {
    _dueClock.cancel();
    super.dispose();
  }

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
    final days = reminderCalendarDaysUntil(reminderDate, now);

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
    final complete = currentStatus != 'completed';
    setState(() => isProcessing = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(complete ? 'Complete reminder?' : 'Reopen reminder?'),
          content: const Text('This changes the reminder status only.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(complete ? 'Complete' : 'Reopen'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await CareHistoryStore(FirebaseFirestore.instance)
          .setReminderCompleted(reminderId, complete);
      if (!mounted) return;
      _showMessage(complete ? 'Reminder completed.' : 'Reminder reopened.');

      if (complete && CareHistoryKind.fromReminder(reminderData['type']) != null &&
          reminderData['petId'] is String) {
        final addHistory = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Add to Health Records?'),
            content: const Text(
              'Confirm the medical event in a prefilled form, or skip to keep only the reminder completed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Skip'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Add to Health Records'),
              ),
            ],
          ),
        );
        if (mounted && addHistory == true) {
          await _openHistory(reminderId, reminderData);
        }
      }
    } catch (_) {
      _showMessage('Unable to update the reminder. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => isProcessing = false);
    }
  }

  Future<void> _openHistory(String id, Map<String, dynamic> data) async {
    final kind = CareHistoryKind.fromReminder(data['type']);
    final petId = data['petId'];
    if (kind == null || petId is! String) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CareHistoryForm(
          petId: petId,
          kind: kind,
          reminderId: id,
          reminder: data,
        ),
      ),
    );
    if (saved == true) _showMessage('Health record saved.');
  }

  Widget? _scheduledDetails(String id, Map<String, dynamic> data) {
    final kind = CareHistoryKind.fromReminder(data['type']);
    final petId = data['petId'];
    if (kind == null || petId is! String) return null;
    final store = CareHistoryStore(FirebaseFirestore.instance);
    final source = data['sourceId'];
    final linked = kind == CareHistoryKind.vaccination &&
            data['sourceType'] == 'vaccination' &&
            data['sourceSlot'] == 'nextDose' &&
            source is String && source.isNotEmpty && !source.contains('/')
        ? source
        : store.linkedRecordId(kind, id, data);
    if (linked == null) return null;
    return switch (kind) {
      CareHistoryKind.vaccination => VaccinationDetailsScreen(
        petId: petId, vaccinationId: linked, schedulingOnly: true,
      ),
      CareHistoryKind.visit => AppointmentDetailsScreen(
        petId: petId, appointmentId: linked, schedulingOnly: true,
      ),
    };
  }

  // =========================================================
  // DELETE REMINDER
  // =========================================================

  Future<void> _deleteReminder({
    required String reminderId,
    required String reminderTitle,
    required Map<String, dynamic> reminderData,
    bool cancel = false,
  }) async {
    if (isProcessing) return;

    final linkedToHealthRecord =
        reminderData['sourceType'] == 'vaccination' ||
        reminderData['sourceType'] == 'appointment';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(cancel ? 'Cancel reminder?' : 'Delete Reminder'),
          content: Text(
            'Are you sure you want to ${cancel ? 'cancel' : 'delete'} '
            '"$reminderTitle"? '
            '${linkedToHealthRecord ? 'The linked Health Records entry will be kept. ' : ''}'
            '${cancel ? 'Pending notifications will stop.' : 'This action cannot be undone.'}',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: Text(cancel ? 'Keep reminder' : 'Cancel'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: Text(
                cancel ? 'Cancel reminder' : 'Delete',
                style: const TextStyle(color: Colors.red),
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
      final reminder = FirebaseFirestore.instance.collection('reminders').doc(reminderId);
      if (cancel) {
        await reminder.update({'status': 'cancelled'});
      } else {
        await reminder.delete();
      }
      _showMessage(cancel ? 'Reminder cancelled.' : 'Reminder deleted.');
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
    final details = _scheduledDetails(reminderId, reminderData);
    return PopupMenuButton<String>(
      enabled: !isProcessing,
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.more_vert,
        size: 20,
        color: PawLinkStyle.secondaryText,
      ),
      onSelected: (value) {
        if (value == 'edit') {
          Navigator.push(context, MaterialPageRoute(builder: (_) => AddReminderScreen(
            reminderId: reminderId, reminder: reminderData,
          )));
        } else if (value == 'status') {
          _updateReminderStatus(
            reminderId: reminderId,
            currentStatus: status,
            reminderData: reminderData,
          );
        } else if (value == 'history') {
          _openHistory(reminderId, reminderData);
        } else if (value == 'schedule' && details != null) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => details));
        } else if (value == 'delete' || value == 'cancel') {
          _deleteReminder(
            reminderId: reminderId,
            reminderTitle: reminderTitle,
            reminderData: reminderData,
            cancel: value == 'cancel',
          );
        }
      },
      itemBuilder: (context) => [
        if (status == 'upcoming') ...[
          const PopupMenuItem(value: 'edit', child: Text('Edit reminder')),
          const PopupMenuItem(value: 'cancel', child: Text('Cancel reminder')),
        ],
        if (details != null)
          const PopupMenuItem(value: 'schedule', child: Text('View linked care')),
        if (status == 'completed' &&
            CareHistoryKind.fromReminder(reminderData['type']) != null)
          const PopupMenuItem(value: 'history', child: Text('Add to Health Records')),
        if (status != 'cancelled') PopupMenuItem<String>(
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
          'Reminders',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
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
                style: TextStyle(color: PawLinkStyle.secondaryText),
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
                        borderRadius: PawLinkStyle.cardRadius,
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
                                    color: PawLinkStyle.secondaryText,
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
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(
                        filters.length,
                        (index) {
                          final selected =
                              selectedFilter == index;

                          return SizedBox(
                            width: 95,
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    selectedFilter = index;
                                  });
                                },
                                borderRadius:
                                    PawLinkStyle.cardRadius,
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
                                        PawLinkStyle.cardRadius,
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

                          if (selectedFilter == 2) return status == 'completed';
                          if (selectedFilter == 3) return status == 'cancelled';
                          if (status != 'upcoming') return false;
                          final overdue = reminderIsOverdue(doc.data(), DateTime.now());
                          return selectedFilter == 1 ? overdue : !overdue;
                        }).toList();

                        reminders.sort((a, b) {
                          final aTimestamp =
                              reminderEventTimestamp(a.data());
                          final bTimestamp =
                              reminderEventTimestamp(b.data());

                          if (aTimestamp == null || bTimestamp == null) {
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
                                  filters[selectedFilter],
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

                            final reminderDate = reminderEventTimestamp(data)?.toDate() ?? DateTime.now();
                            final notification = data['reminderDateTime'];
                            final clinic = data['clinic'];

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
                                dueText: status == 'cancelled' ? 'Cancelled' : _getDueText(
                                  reminderDate,
                                  completed,
                                ),
                                category: type,
                                completed: completed,
                                notification: data['eventDateTime'] is Timestamp && notification is Timestamp
                                    ? '${_formatDate(notification.toDate())} at ${_formatTime(notification.toDate())}'
                                    : null,
                                clinic: clinic is String && clinic.isNotEmpty ? clinic : null,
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
    final completed = selectedFilter == 2;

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
              'No ${filters[selectedFilter].toLowerCase()} reminders',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              completed
                  ? 'Completed reminders will appear here.'
                  : selectedFilter == 1
                      ? 'Past-due reminders will appear here.'
                      : selectedFilter == 3
                      ? 'Cancelled reminders will appear here.'
                      : 'Add a reminder to keep track of your pet care schedule.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PawLinkStyle.secondaryText,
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
  final String? notification;
  final String? clinic;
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
    required this.notification,
    required this.clinic,
    required this.actionMenu,
  });

  @override
  Widget build(BuildContext context) {
    const green = PawLinkStyle.midnight;

    final overdue = dueText == 'Overdue';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: PawLinkStyle.outline,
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
                      color: PawLinkStyle.secondaryText,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        date,
                        style: TextStyle(
                          color: PawLinkStyle.secondaryText,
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
                      color: PawLinkStyle.secondaryText,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      time,
                      style: TextStyle(
                        color: PawLinkStyle.secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),

                if (notification != null) Text('Notification: $notification',
                  style: const TextStyle(color: PawLinkStyle.secondaryText, fontSize: 11)),
                if (clinic != null) Text('Clinic: $clinic',
                  style: const TextStyle(color: PawLinkStyle.secondaryText, fontSize: 11)),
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
                        borderRadius: PawLinkStyle.cardRadius,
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
                            ? PawLinkStyle.apricot
                            : overdue
                                ? const Color(0xFFFFEEEE)
                                : const Color(0xFFFFF5E8),
                        borderRadius:
                            PawLinkStyle.cardRadius,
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
                                ? PawLinkStyle.success
                                : overdue
                                    ? PawLinkStyle.warning
                                    : PawLinkStyle.caution,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dueText,
                            style: TextStyle(
                              color: completed
                                  ? PawLinkStyle.success
                                  : overdue
                                      ? PawLinkStyle.warning
                                      : PawLinkStyle.caution,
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
