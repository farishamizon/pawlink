import 'package:flutter/material.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  static bool get hasUnreadAlerts =>
      _AlertsScreenState.alerts.any((alert) => alert['read'] == false);
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  static const Color green = Color(0xFF0F9D58);
  static const Color lightGreen = Color(0xFFF0F9F3);

  String selectedFilter = 'All';

  static final List<Map<String, dynamic>> alerts = [
    {
      'title': 'Vaccination Reminder',
      'message': "Milo's rabies vaccination is due soon.",
      'time': '2 hours ago',
      'type': 'Reminders',
      'icon': Icons.vaccines_outlined,
      'color': const Color(0xFF0F9D58),
      'read': false,
    },
    {
      'title': 'Upcoming Vet Appointment',
      'message': 'Luna has an upcoming veterinary appointment.',
      'time': '5 hours ago',
      'type': 'Reminders',
      'icon': Icons.medical_services_outlined,
      'color': const Color(0xFF3186D3),
      'read': false,
    },
    {
      'title': 'Lost Pet Mode Activated',
      'message': 'Lost Pet Mode was activated for Milo.',
      'time': 'Yesterday',
      'type': 'Security',
      'icon': Icons.notifications_active_outlined,
      'color': const Color(0xFFE94B5B),
      'read': true,
    },
    {
      'title': 'New Pet Registered',
      'message': 'Luna was added to your PawLink account.',
      'time': '2 days ago',
      'type': 'Activity',
      'icon': Icons.pets,
      'color': const Color(0xFF0F9D58),
      'read': true,
    },
    {
      'title': 'Account Security',
      'message': 'Your account was signed in successfully.',
      'time': '3 days ago',
      'type': 'Security',
      'icon': Icons.shield_outlined,
      'color': const Color(0xFF8055C8),
      'read': true,
    },
  ];

  List<Map<String, dynamic>> get filteredAlerts {
    if (selectedFilter == 'All') return alerts;

    return alerts.where((alert) => alert['type'] == selectedFilter).toList();
  }

  int get unreadCount => alerts.where((alert) => alert['read'] == false).length;

  void _markAllRead() {
    setState(() {
      for (final alert in alerts) {
        alert['read'] = true;
      }
    });
  }

  Widget _filterChip(String title) {
    final selected = selectedFilter == title;

    return ChoiceChip(
      label: Text(title),
      selected: selected,
      onSelected: (_) {
        setState(() {
          selectedFilter = title;
        });
      },
      selectedColor: green,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.black54,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(color: selected ? green : Colors.grey.shade300),
      showCheckmark: false,
    );
  }

  Widget _alertCard(Map<String, dynamic> alert) {
    final bool isRead = alert['read'] as bool;
    final Color alertColor = alert['color'] as Color;

    return InkWell(
      onTap: () {
        setState(() {
          alert['read'] = true;
        });
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isRead ? Colors.white : lightGreen,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isRead
                ? Colors.grey.shade200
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
                alert['icon'] as IconData,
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
                          alert['title'] as String,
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
                    alert['message'] as String,
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.access_time,
                        color: Colors.grey,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        alert['time'] as String,
                        style: const TextStyle(
                          color: Colors.grey,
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
    final visibleAlerts = filteredAlerts;

    return Scaffold(
      backgroundColor: const Color(0xFFFAFBFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: green),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Alerts',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        actions: [
          TextButton(
            onPressed: unreadCount == 0 ? null : _markAllRead,
            child: const Text('Mark all read'),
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
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    unreadCount == 0
                        ? "You're all caught up!"
                        : 'You have $unreadCount unread notifications.',
                    style: const TextStyle(color: Colors.black54, fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('All'),
                        const SizedBox(width: 8),
                        _filterChip('Reminders'),
                        const SizedBox(width: 8),
                        _filterChip('Security'),
                        const SizedBox(width: 8),
                        _filterChip('Activity'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: visibleAlerts.isEmpty
                  ? const Center(
                      child: Text(
                        'No notifications found.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(20),
                      itemCount: visibleAlerts.length,
                      itemBuilder: (context, index) {
                        return _alertCard(visibleAlerts[index]);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
