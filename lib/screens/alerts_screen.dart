import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.blue;

  String selectedFilter = 'All';
  bool isMarkingAll = false;

  String getCategory(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString().toLowerCase();

    if (type == 'reminders' ||
        type == 'reminder' ||
        type == 'vaccination' ||
        type == 'vet appointment') {
      return 'Reminders';
    }

    if (type == 'security' || type == 'lostpetmode') {
      return 'Security';
    }

    return 'Activity';
  }

  IconData getIcon(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString().toLowerCase();

    if (type == 'vaccination') return Icons.vaccines_outlined;
    if (type == 'vet appointment') {
      return Icons.medical_services_outlined;
    }

    switch (getCategory(data)) {
      case 'Reminders':
        return Icons.notifications_active_outlined;
      case 'Security':
        return Icons.shield_outlined;
      default:
        return Icons.pets;
    }
  }

  Color getAlertColor(Map<String, dynamic> data) {
    switch (getCategory(data)) {
      case 'Reminders':
        return green;
      case 'Security':
        return const Color(0xFF8055C8);
      default:
        return const Color(0xFF3186D3);
    }
  }

  String formatTime(dynamic value) {
    if (value is! Timestamp) return 'Just now';

    final date = value.toDate();
    final difference = DateTime.now().difference(date);

    if (difference.isNegative) return 'Just now';
    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inMinutes < 60) {
      return '${difference.inMinutes} min ago';
    }
    if (difference.inHours < 24) {
      return '${difference.inHours} hours ago';
    }
    if (difference.inDays == 1) return 'Yesterday';
    if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    }

    return '${date.day}/${date.month}/${date.year}';
  }

  Future<void> markAsRead(
    QueryDocumentSnapshot<Map<String, dynamic>> alert,
  ) async {
    if (alert.data()['isRead'] == true) return;

    try {
      await alert.reference.update({'isRead': true});
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update notification: $e')),
      );
    }
  }

  Future<void> markAllRead(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> alerts,
  ) async {
    if (isMarkingAll) return;

    final unread = alerts
        .where((alert) => alert.data()['isRead'] == false)
        .toList();

    if (unread.isEmpty) return;

    setState(() => isMarkingAll = true);

    try {
      final db = FirebaseFirestore.instance;

      // Stay below Firestore's batch write limit.
      for (var i = 0; i < unread.length; i += 400) {
        final batch = db.batch();
        final end = i + 400 < unread.length
            ? i + 400
            : unread.length;

        for (final alert in unread.sublist(i, end)) {
          batch.update(alert.reference, {'isRead': true});
        }

        await batch.commit();
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to mark all as read: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => isMarkingAll = false);
      }
    }
  }

  Widget filterChip(String title) {
    final selected = selectedFilter == title;

    return ChoiceChip(
      label: Text(title),
      selected: selected,
      onSelected: (_) {
        setState(() => selectedFilter = title);
      },
      selectedColor: green,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? Colors.white : PawLinkStyle.secondaryText,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: selected ? green : Colors.grey.shade300,
      ),
      showCheckmark: false,
    );
  }

  Widget alertCard(
    QueryDocumentSnapshot<Map<String, dynamic>> alert,
  ) {
    final data = alert.data();
    final isRead = data['isRead'] == true;
    final alertColor = getAlertColor(data);

    return InkWell(
      onTap: () => markAsRead(alert),
      borderRadius: PawLinkStyle.cardRadius,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isRead ? Colors.white : lightGreen,
          borderRadius: PawLinkStyle.cardRadius,
          border: Border.all(
            color: isRead
                ? PawLinkStyle.outline
                : green.withValues(alpha: 0.22),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: alertColor.withValues(alpha: 0.10),
              child: Icon(
                getIcon(data),
                color: alertColor,
                size: 25,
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
                          (data['title'] ?? 'Notification').toString(),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (!isRead)
                        Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: green,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    (data['message'] ?? '').toString(),
                    style: const TextStyle(
                      color: PawLinkStyle.secondaryText,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.access_time,
                        color: PawLinkStyle.secondaryText,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        formatTime(data['createdAt']),
                        style: const TextStyle(
                          color: PawLinkStyle.secondaryText,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (!authSnapshot.hasData) {
          return const Scaffold(
            body: Center(child: Text('Please log in again.')),
          );
        }

        final uid = authSnapshot.data!.uid;

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('notifications')
              .where('userId', isEqualTo: uid)
              .snapshots(),
          builder: (context, snapshot) {
            final alerts = snapshot.data?.docs.toList() ?? [];

            alerts.sort((a, b) {
              final aTime = a.data()['createdAt'];
              final bTime = b.data()['createdAt'];

              final aDate = aTime is Timestamp
                  ? aTime.toDate()
                  : DateTime.fromMillisecondsSinceEpoch(0);
              final bDate = bTime is Timestamp
                  ? bTime.toDate()
                  : DateTime.fromMillisecondsSinceEpoch(0);

              return bDate.compareTo(aDate);
            });

            final unreadCount = alerts
                .where((alert) => alert.data()['isRead'] == false)
                .length;

            final visibleAlerts = selectedFilter == 'All'
                ? alerts
                : alerts.where((alert) {
                    return getCategory(alert.data()) == selectedFilter;
                  }).toList();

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
                  'Alerts',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: unreadCount == 0 || isMarkingAll
                        ? null
                        : () => markAllRead(alerts),
                    child: Text(
                      isMarkingAll ? 'Updating...' : 'Mark all read',
                    ),
                  ),
                ],
              ),
              body: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      color: Colors.white,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Stay Updated 🐾',
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            unreadCount == 0
                                ? "You're all caught up!"
                                : 'You have $unreadCount unread notifications.',
                            style: const TextStyle(
                              color: PawLinkStyle.secondaryText,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 18),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                filterChip('All'),
                                const SizedBox(width: 8),
                                filterChip('Reminders'),
                                const SizedBox(width: 8),
                                filterChip('Security'),
                                const SizedBox(width: 8),
                                filterChip('Activity'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: snapshot.hasError
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  'Unable to load notifications:\n${snapshot.error}',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : !snapshot.hasData
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    color: green,
                                  ),
                                )
                              : visibleAlerts.isEmpty
                                  ? const Center(
                                      child: Text(
                                        'No notifications found.',
                                        style: TextStyle(
                                          color: PawLinkStyle.secondaryText,
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.all(20),
                                      itemCount: visibleAlerts.length,
                                      itemBuilder: (context, index) {
                                        return alertCard(
                                          visibleAlerts[index],
                                        );
                                      },
                                    ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
