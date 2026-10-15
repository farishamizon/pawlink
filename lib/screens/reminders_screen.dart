import 'package:flutter/material.dart';
import 'add_reminder_screen.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  static const green = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

  int selectedFilter = 0;

  final List<String> filters = [
    'Upcoming',
    'Completed',
  ];

  @override
  Widget build(BuildContext context) {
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
            onPressed: () {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => const AddReminderScreen(),
    ),
  );
},
            icon: const Icon(
              Icons.add_circle_outline,
              color: green,
              size: 28,
            ),
          ),
        ],
      ),

      body: SafeArea(
        child: Column(
          children: [
            // HEADER
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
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
                        crossAxisAlignment: CrossAxisAlignment.start,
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

            // FILTER
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 15),
              child: Row(
                children: List.generate(
                  filters.length,
                  (index) {
                    final selected = selectedFilter == index;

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
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? green
                                  : const Color(0xFFF5F5F5),
                              borderRadius: BorderRadius.circular(12),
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

            // REMINDER CONTENT
            Expanded(
              child: selectedFilter == 0
                  ? _upcomingReminders()
                  : _completedReminders(),
            ),
          ],
        ),
      ),

      // TEMPORARY ADD BUTTON
      floatingActionButton: FloatingActionButton.extended(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const AddReminderScreen(),
      ),
    );
  },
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

  Widget _upcomingReminders() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
      children: const [
        Text(
          'Upcoming',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),

        SizedBox(height: 14),

        _ReminderCard(
          icon: Icons.vaccines_outlined,
          iconColor: green,
          title: 'Rabies Vaccine',
          petName: 'Milo',
          date: '20 September 2026',
          time: '9:00 AM',
          dueText: '3 days left',
          category: 'Vaccination',
        ),

        SizedBox(height: 12),

        _ReminderCard(
          icon: Icons.medical_services_outlined,
          iconColor: Colors.blue,
          title: 'Vet Appointment',
          petName: 'Luna',
          date: '25 September 2026',
          time: '10:30 AM',
          dueText: '8 days left',
          category: 'Appointment',
        ),

        SizedBox(height: 12),

        _ReminderCard(
          icon: Icons.content_cut_outlined,
          iconColor: Colors.orange,
          title: 'Grooming',
          petName: 'Milo',
          date: '2 October 2026',
          time: '2:00 PM',
          dueText: '15 days left',
          category: 'Pet Care',
        ),
      ],
    );
  }

  Widget _completedReminders() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
      children: const [
        Text(
          'Completed',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),

        SizedBox(height: 14),

        _ReminderCard(
          icon: Icons.vaccines_outlined,
          iconColor: green,
          title: 'DHPP Vaccine',
          petName: 'Milo',
          date: '12 May 2026',
          time: '9:30 AM',
          dueText: 'Completed',
          category: 'Vaccination',
          completed: true,
        ),

        SizedBox(height: 12),

        _ReminderCard(
          icon: Icons.medical_services_outlined,
          iconColor: Colors.blue,
          title: 'General Check-up',
          petName: 'Luna',
          date: '5 June 2026',
          time: '11:00 AM',
          dueText: 'Completed',
          category: 'Appointment',
          completed: true,
        ),
      ],
    );
  }
}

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

  const _ReminderCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.petName,
    required this.date,
    required this.time,
    required this.dueText,
    required this.category,
    this.completed = false,
  });

  @override
  Widget build(BuildContext context) {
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

                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: Colors.grey.shade500,
                      ),
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit'),
                        ),
                        PopupMenuItem(
                          value: 'complete',
                          child: Text('Mark as completed'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                      ],
                    ),
                  ],
                ),

                Text(
                  petName,
                  style: const TextStyle(
                    color: Color(0xFF0F9D58),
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
                        color: iconColor.withValues(alpha: 0.08),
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
                            : const Color(0xFFFFF5E8),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            completed
                                ? Icons.check_circle
                                : Icons.notifications_none,
                            size: 12,
                            color: completed
                                ? const Color(0xFF0F9D58)
                                : Colors.orange,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dueText,
                            style: TextStyle(
                              color: completed
                                  ? const Color(0xFF0F9D58)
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