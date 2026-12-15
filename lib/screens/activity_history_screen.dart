import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';

class ActivityHistoryScreen extends StatefulWidget {
  const ActivityHistoryScreen({super.key});

  @override
  State<ActivityHistoryScreen> createState() =>
      _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.blue;

  String selectedFilter = 'All';

  final List<Map<String, dynamic>> activities = [
    {
      'title': 'Vaccination Record Updated',
      'description': "Milo's vaccination record was updated.",
      'pet': 'Milo',
      'date': 'Today',
      'time': '1 hour ago',
      'category': 'Health',
      'icon': Icons.vaccines_outlined,
      'color': green,
    },
    {
      'title': 'Vet Appointment Added',
      'description': 'A veterinary appointment was added for Luna.',
      'pet': 'Luna',
      'date': 'Today',
      'time': '3 hours ago',
      'category': 'Health',
      'icon': Icons.medical_services_outlined,
      'color': Color(0xFF3186D3),
    },
    {
      'title': 'Lost Pet Mode Activated',
      'description': 'Lost Pet Mode was activated for Milo.',
      'pet': 'Milo',
      'date': 'Yesterday',
      'time': 'Yesterday',
      'category': 'Security',
      'icon': Icons.notifications_active_outlined,
      'color': Color(0xFFE94B5B),
    },
    {
      'title': 'Pet Profile Created',
      'description': 'Luna was registered in PawLink.',
      'pet': 'Luna',
      'date': 'Earlier',
      'time': '2 days ago',
      'category': 'Pets',
      'icon': Icons.pets,
      'color': green,
    },
    {
      'title': 'Pet Profile Updated',
      'description': "Milo's basic information was updated.",
      'pet': 'Milo',
      'date': 'Earlier',
      'time': '4 days ago',
      'category': 'Pets',
      'icon': Icons.edit_note_outlined,
      'color': Color(0xFF8055C8),
    },
    {
      'title': 'Vaccination Reminder Created',
      'description': 'A rabies vaccination reminder was added for Milo.',
      'pet': 'Milo',
      'date': 'Earlier',
      'time': '5 days ago',
      'category': 'Health',
      'icon': Icons.event_note_outlined,
      'color': green,
    },
  ];

  List<Map<String, dynamic>> get filteredActivities {
    if (selectedFilter == 'All') return activities;

    return activities
        .where((activity) => activity['category'] == selectedFilter)
        .toList();
  }

  Widget _filterChip(String label) {
    final bool selected = selectedFilter == label;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() {
          selectedFilter = label;
        });
      },
      selectedColor: green,
      backgroundColor: Colors.white,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected ? Colors.white : PawLinkStyle.secondaryText,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: selected ? green : Colors.grey.shade300,
      ),
    );
  }

  Widget _activityCard(Map<String, dynamic> activity) {
    final Color color = activity['color'] as Color;

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: PawLinkStyle.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: color.withValues(alpha: 0.10),
            child: Icon(
              activity['icon'] as IconData,
              color: color,
              size: 24,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activity['title'] as String,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  activity['description'] as String,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PawLinkStyle.secondaryText,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: PawLinkStyle.cardRadius,
                      ),
                      child: Text(
                        activity['pet'] as String,
                        style: const TextStyle(
                          color: green,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.access_time,
                      size: 13,
                      color: PawLinkStyle.secondaryText,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      activity['time'] as String,
                      style: const TextStyle(
                        fontSize: 11,
                        color: PawLinkStyle.secondaryText,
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

  Widget _timelineGroup(
    String heading,
    List<Map<String, dynamic>> items,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: 18,
            bottom: 13,
          ),
          child: Text(
            heading,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ...items.map(_activityCard),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = filteredActivities;

    final today = visible
        .where((activity) => activity['date'] == 'Today')
        .toList();

    final yesterday = visible
        .where((activity) => activity['date'] == 'Yesterday')
        .toList();

    final earlier = visible
        .where((activity) => activity['date'] == 'Earlier')
        .toList();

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
          'Activity History',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your Pet Activities 🐾',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Keep track of important updates and actions.',
                    style: TextStyle(
                      color: PawLinkStyle.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('All'),
                        const SizedBox(width: 8),
                        _filterChip('Health'),
                        const SizedBox(width: 8),
                        _filterChip('Pets'),
                        const SizedBox(width: 8),
                        _filterChip('Security'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? const Center(
                      child: Text(
                        'No activities found.',
                        style: TextStyle(color: PawLinkStyle.secondaryText),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      children: [
                        _timelineGroup('Today', today),
                        _timelineGroup('Yesterday', yesterday),
                        _timelineGroup('Earlier', earlier),
                        const SizedBox(height: 20),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
