import 'package:flutter/material.dart';

import 'pets_screen.dart';
import 'reminders_screen.dart';
import 'add_pet_screen.dart';
import 'select_pet_qr_screen.dart';
import 'lost_pet_mode_screen.dart';
import 'alerts_screen.dart';
import 'activity_history_screen.dart';
import 'user_profile_screen.dart';
import 'found_pet_reports_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const Color pawGreen = Color(0xFF119447);
  static const Color lightGreen = Color(0xFFF0F9F3);

  int selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFBFA),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // TOP BAR
              Row(
                children: [
                  const Spacer(),
                  Stack(
                    children: [
                      IconButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const AlertsScreen(),
                            ),
                          );

                          if (mounted) {
                            setState(() {});
                          }
                        },

                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          size: 28,
                        ),
                      ),
                      if (AlertsScreen.hasUnreadAlerts)
                        Positioned(
                          right: 9,
                          top: 8,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 5),

              // GREETING
              const Text(
                'Welcome back,',
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),

              const SizedBox(height: 3),

              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(
                    child: Text(
                      'Farisha 🐾',
                      style: TextStyle(
                        color: pawGreen,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      color: lightGreen,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFD5EDDD),
                        width: 2,
                      ),
                    ),
                    child: const Icon(Icons.pets, color: pawGreen, size: 31),
                  ),
                ],
              ),

              const Text(
                "Let's keep your furry friends\nhappy and healthy!",
                style: TextStyle(
                  color: Colors.black54,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),

              const SizedBox(height: 24),

              // PET SUMMARY
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFDCEFE2)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 45,
                      height: 45,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.pets, color: pawGreen),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total Registered Pets',
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 11,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '2',
                            style: TextStyle(
                              color: pawGreen,
                              fontSize: 27,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const PetsScreen(),
                                ),
                              );
                            },
                            child: const Text(
                              'View all pets ›',
                              style: TextStyle(
                                color: pawGreen,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    _petAvatar('Milo', Icons.pets),
                    const SizedBox(width: 8),
                    _petAvatar('Luna', Icons.pets),

                    const SizedBox(width: 8),

                    Column(
                      children: [
                        InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const AddPetScreen(),
                              ),
                            );
                          },
                          child: Container(
                            width: 43,
                            height: 43,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFD4E9DB),
                              ),
                            ),
                            child: const Icon(Icons.add, color: pawGreen),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text('Add Pet', style: TextStyle(fontSize: 9)),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 25),

              _sectionHeader('Upcoming Reminders', action: 'View All'),

              const SizedBox(height: 11),

              _reminderCard(
                icon: Icons.shield_outlined,
                title: 'Rabies Vaccine',
                pet: 'Milo',
                date: '20 September 2026',
                status: '3 days left',
              ),

              const SizedBox(height: 10),

              _reminderCard(
                icon: Icons.medical_services_outlined,
                title: 'Vet Appointment',
                pet: 'Luna',
                date: '25 September 2026',
                status: '8 days left',
              ),

              const SizedBox(height: 26),

              const Text(
                'Quick Actions',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  // ADD PET
                  Expanded(
                    child: _quickAction(
                      icon: Icons.add,
                      title: 'Add Pet',
                      subtitle: 'Register new pet',
                      color: pawGreen,
                      background: const Color(0xFFF0F9F3),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const AddPetScreen(),
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(width: 10),

                  // QR CODE
                  Expanded(
                    child: _quickAction(
                      icon: Icons.qr_code_rounded,
                      title: 'QR Code',
                      subtitle: 'View pet QR',
                      color: const Color(0xFF3579B8),
                      background: const Color(0xFFEFF6FC),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SelectPetQRScreen(),
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(width: 10),

                  // LOST PET MODE
                  Expanded(
                    child: _quickAction(
                      icon: Icons.notifications_active_outlined,
                      title: 'Lost Pet Mode',
                      subtitle: 'Activate now',
                      color: const Color(0xFFE74C5B),
                      background: const Color(0xFFFFF0F1),
                      // Navigation will be added later.
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const LostPetModeScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

// FOUND PET REPORTS
SizedBox(
  width: double.infinity,
  child: _quickAction(
    icon: Icons.mark_email_unread_outlined,
    title: 'Found Pet Reports',
    subtitle: 'View reports submitted by people who found your missing pets',
    color: const Color(0xFF8B5CF6),
    background: const Color(0xFFF5F0FF),
    onTap: () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => const FoundPetReportsScreen(),
        ),
      );
    },
  ),
),

const SizedBox(height: 27),

_sectionHeader('Recent Activity'),

              const SizedBox(height: 11),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ActivityHistoryScreen(),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: const Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: lightGreen,
                        child: Icon(Icons.fact_check_outlined, color: pawGreen),
                      ),
                      SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Milo's vaccination record",
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'updated',
                              style: TextStyle(
                                color: Colors.black54,
                                fontSize: 11,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              '1 hour ago',
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: Colors.grey),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),

      // FYP1 BOTTOM NAVIGATION
      bottomNavigationBar: NavigationBar(
        height: 72,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDFF3E5),
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) {
          if (index == 1) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const PetsScreen()),
            );
            return;
          }

          if (index == 2) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const RemindersScreen()),
            );
            return;
          }

          if (index == 3) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const AlertsScreen()),
            );
            return;
          }
          if (index == 4) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const UserProfileScreen(),
              ),
            );
            return;
          }
          if (index == 0) {
            setState(() {
              selectedIndex = 0;
            });
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: pawGreen),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.pets_outlined),
            selectedIcon: Icon(Icons.pets, color: pawGreen),
            label: 'Pets',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month, color: pawGreen),
            label: 'Reminders',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_none_rounded),
            selectedIcon: Icon(Icons.notifications, color: pawGreen),
            label: 'Alerts',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: pawGreen),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _petAvatar(String name, IconData icon) {
    return Column(
      children: [
        Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFD4E9DB)),
          ),
          child: Icon(icon, color: pawGreen, size: 22),
        ),
        const SizedBox(height: 4),
        Text(
          name,
          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _sectionHeader(String title, {String? action}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const RemindersScreen(),
                ),
              );
            },
            child: Text(
              action,
              style: const TextStyle(color: pawGreen, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _reminderCard({
    required IconData icon,
    required String title,
    required String pet,
    required String date,
    required String status,
  }) {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const RemindersScreen()),
        );
      },
      borderRadius: BorderRadius.circular(15),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 23,
              backgroundColor: lightGreen,
              child: Icon(icon, color: pawGreen, size: 22),
            ),

            const SizedBox(width: 13),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    pet,
                    style: const TextStyle(color: Colors.black54, fontSize: 11),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_outlined,
                        size: 11,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        date,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Text(
              status,
              style: const TextStyle(
                color: Colors.deepOrange,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),

            const SizedBox(width: 3),

            const Icon(Icons.chevron_right, color: Colors.grey, size: 19),
          ],
        ), // Row
      ), // Container
    ); // InkWell
  }

  Widget _quickAction({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required Color background,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        height: 125,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 13),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withValues(alpha: 0.12)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(height: 9),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 9),
            ),
          ],
        ),
      ),
    );
  }
}
