import 'pet_portrait.dart';
import 'dashboard_header.dart';

import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../services/reminder_timing.dart';
import '../theme/pawlink_style.dart';
import 'add_pet_screen.dart';
import 'alerts_screen.dart';
import 'found_pet_reports_screen.dart';
import 'lost_pet_mode_screen.dart';
import 'pet_profile_screen.dart';
import 'pets_screen.dart';
import 'reminders_screen.dart';
import 'select_pet_qr_screen.dart';
import 'user_profile_screen.dart';

import 'package:flutter/foundation.dart';

typedef DashboardPet = ({
  String id,
  String name,
  String species,
  String photoUrl,
});

enum DashboardDestination {
  pets,
  reminders,
  alerts,
  profile,
  addPet,
  qrCode,
  lostPetMode,
  foundPetReports,
}

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final owner = FirebaseAuth.instance.currentUser;
    final db = FirebaseFirestore.instance;
    final uid = owner?.uid;
    return OwnerDashboard(
      ownerName: uid == null
          ? null
          : db.collection('users').doc(uid).snapshots().map((event) {
              for (final field in ['fullName', 'name', 'displayName']) {
                final value = event.data()?[field];
                if (value is String && value.trim().isNotEmpty) {
                  return value.trim();
                }
              }
              return owner?.displayName?.trim() ?? '';
            }),
      fallbackName: owner?.displayName?.trim() ?? '',
      unreadAlerts: uid == null
          ? null
          : db
                .collection('notifications')
                .where('userId', isEqualTo: uid)
                .where('isRead', isEqualTo: false)
                .snapshots()
                .map((event) => event.docs.isNotEmpty),
      pets: uid == null
          ? null
          : db
                .collection('pets')
                .where('ownerId', isEqualTo: uid)
                .snapshots()
                .map(
                  (event) => event.docs.map((doc) {
                    final pet = doc.data();
                    return (
                      id: doc.id,
                      name: (pet['name'] ?? 'Pet').toString(),
                      species: (pet['species'] ?? '').toString(),
                      photoUrl: (pet['photoUrl'] ?? '').toString(),
                    );
                  }).toList(),
                ),
      onOpenPet: (petId) => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => PetProfileScreen(petId: petId)),
      ),
      reminders: uid == null
          ? null
          : db
                .collection('reminders')
                .where('ownerId', isEqualTo: uid)
                .snapshots()
                .map((event) => event.docs.map((doc) => doc.data()).toList()),
      onOpen: (destination) => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => switch (destination) {
            DashboardDestination.pets => const PetsScreen(),
            DashboardDestination.reminders => const RemindersScreen(),
            DashboardDestination.alerts => const AlertsScreen(),
            DashboardDestination.profile => const UserProfileScreen(),
            DashboardDestination.addPet => const AddPetScreen(),
            DashboardDestination.qrCode => const SelectPetQRScreen(),
            DashboardDestination.lostPetMode => const LostPetModeScreen(),
            DashboardDestination.foundPetReports =>
              const FoundPetReportsScreen(),
          },
        ),
      ),
    );
  }
}

class OwnerDashboard extends StatelessWidget {
  const OwnerDashboard({
    super.key,
    required this.onOpen,
    required this.onOpenPet,
    this.ownerName,
    this.fallbackName = '',
    this.unreadAlerts,
    this.pets,
    this.reminders,
  });

  final ValueChanged<DashboardDestination> onOpen;
  final ValueChanged<String> onOpenPet;
  final Stream<String>? ownerName;
  final String fallbackName;
  final Stream<bool>? unreadAlerts;
  final Stream<List<DashboardPet>>? pets;
  final Stream<List<Map<String, dynamic>>>? reminders;

  static const _navigation = [
    DashboardDestination.pets,
    DashboardDestination.reminders,
    DashboardDestination.alerts,
    DashboardDestination.profile,
  ];

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 17.5;
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final desktop =
        kIsWeb && MediaQuery.sizeOf(context).width >= 1200 && !largeText;
    return Scaffold(
      backgroundColor: PawLinkStyle.midnight,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: SafeArea(
          child: Row(
            children: [
              if (desktop) _desktopNavigation(),
              Expanded(
                child: Container(
                  width: double.infinity,
                  height: double.infinity,
                  color: PawLinkStyle.ivory,
                  child: LayoutBuilder(
                    builder: (context, viewport) {
                      final dense =
                          viewport.maxHeight < 600 || viewport.maxWidth < 380;
                      final room = largeText
                          ? 0.0
                          : ((viewport.maxHeight - 670) / 200).clamp(0.0, 1.0);
                      final tabletPortrait =
                          portrait && viewport.maxWidth >= 600;
                      final tabletRoom = tabletPortrait && !largeText
                          ? math.min(
                              ((viewport.maxWidth - 600) / 200).clamp(0.0, 1.0),
                              ((viewport.maxHeight - 720) / 400).clamp(
                                0.0,
                                1.0,
                              ),
                            )
                          : 0.0;
                      final short = viewport.maxHeight < 500 && !largeText;
                      final gap = desktop
                          ? 24.0
                          : (short
                                    ? 2.0
                                    : dense
                                    ? 4.0
                                    : 8.0) +
                                4 * room +
                                12 * tabletRoom;
                      final inset = desktop
                          ? 32.0
                          : viewport.maxWidth < 380
                          ? 12.0
                          : PawLinkStyle.inset;
                      final wide =
                          !portrait && viewport.maxWidth >= 720 && !largeText;
                      final minContentHeight = tabletRoom > 0
                          ? math.max(0.0, viewport.maxHeight - gap - 28)
                          : room > 0 && viewport.maxWidth < 600
                          ? viewport.maxHeight - gap - 60
                          : 0.0;
                      final summaryCards = [
                        _petSummary(dense, room, tabletRoom, short),
                        _reminderSummary(
                          dense,
                          viewport.maxHeight >= 650 ? 2 : 1,
                          tabletRoom,
                          short,
                        ),
                      ];

                      final sections = [
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: summaryCards.first),
                              SizedBox(width: gap),
                              Expanded(child: summaryCards.last),
                            ],
                          )
                        else
                          ...summaryCards,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Quick Actions',
                              style: PawLinkStyle.title.copyWith(
                                fontSize: short ? 11 : 16,
                              ),
                            ),
                            SizedBox(height: dense ? 5 : 8),
                            _actions(
                              dense,
                              largeText,
                              room,
                              portrait,
                              tabletRoom,
                            ),
                          ],
                        ),
                      ];

                      // This has zero scroll extent when all sections fit. Intrinsic
                      // heights let the same view scroll with larger text or less room.
                      return SingleChildScrollView(
                        key: const Key('dashboard-scroll'),
                        padding: EdgeInsets.only(bottom: gap),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: desktop ? 1280 : 960,
                              minHeight: minContentHeight,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DashboardHeader(
                                  ownerName: ownerName,
                                  fallbackName: fallbackName,
                                  unreadAlerts: unreadAlerts,
                                  onOpenAlerts: () =>
                                      onOpen(DashboardDestination.alerts),
                                  compact: dense || viewport.maxHeight < 700,
                                  tabletPortrait: tabletPortrait,
                                  short: short,
                                ),
                                if (tabletRoom > 0) ...[
                                  // Put each section in the height-constrained column
                                  // so its extra space is shared across all three gaps.
                                  for (final section in sections) ...[
                                    SizedBox(height: gap),
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: inset,
                                      ),
                                      child: section,
                                    ),
                                  ],
                                ] else ...[
                                  SizedBox(height: gap),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: inset,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: gap,
                                      children: sections,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: desktop
          ? null
          : AnnotatedRegion<SystemUiOverlayStyle>(
              value: PawLinkStyle.navigationOverlay,
              child: NavigationBar(
                height: largeText ? 68 : 64,
                // The destinations retain their tooltips and semantics when the
                // labels no longer fit alongside each other.
                labelBehavior: largeText
                    ? NavigationDestinationLabelBehavior.onlyShowSelected
                    : NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (index) {
                  if (index > 0) onOpen(_navigation[index - 1]);
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.pets_outlined),
                    label: 'Pets',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calendar_month_outlined),
                    label: 'Reminders',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.notifications_none_rounded),
                    label: 'Alerts',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    label: 'Profile',
                  ),
                ],
              ),
            ),
    );
  }

  Widget _desktopNavigation() {
    return Container(
      key: const Key('desktop-navigation'),
      width: 220,
      color: PawLinkStyle.midnight,
      child: NavigationRail(
        backgroundColor: PawLinkStyle.midnight,
        extended: true,
        minExtendedWidth: 220,
        selectedIndex: 0,
        useIndicator: true,
        indicatorColor: const Color(0xFFF2D36E),
        selectedIconTheme: const IconThemeData(color: PawLinkStyle.midnight),
        unselectedIconTheme: const IconThemeData(color: Colors.white70),
        selectedLabelTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
        unselectedLabelTextStyle: const TextStyle(color: Colors.white70),
        leading: const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'PawLink',
            style: TextStyle(
              color: Color(0xFFF2D36E),
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        onDestinationSelected: (index) {
          if (index > 0) {
            onOpen(_navigation[index - 1]);
          }
        },
        destinations: const [
          NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: Text('Home'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.pets_outlined),
            label: Text('Pets'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.calendar_month_outlined),
            label: Text('Reminders'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.notifications_none_rounded),
            label: Text('Alerts'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.person_outline),
            label: Text('Profile'),
          ),
        ],
      ),
    );
  }

  Widget _petSummary(
    bool dense,
    double room,
    double tabletRoom,
    bool short,
  ) => _surface(
    color: PawLinkStyle.mist,
    padding: EdgeInsets.fromLTRB(
      12 + 7 * tabletRoom,
      6 * tabletRoom,
      8 + 10 * tabletRoom,
      (dense ? 8 : 12) + 10 * tabletRoom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(
          'Your Pets',
          'View all pets',
          DashboardDestination.pets,
          compact: short,
        ),
        StreamBuilder<List<DashboardPet>>(
          stream: pets,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Unable to load pets.');
            if (!snapshot.hasData && pets != null) {
              return const LinearProgressIndicator(
                semanticsLabel: 'Loading pets',
              );
            }
            final records = snapshot.data ?? const [];
            if (records.isEmpty) return const Text('No registered pets yet.');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${records.length} Registered ${records.length == 1 ? 'Pet' : 'Pets'}',
                  style: const TextStyle(
                    color: PawLinkStyle.midnight,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: dense ? 4 : 8),
                _petCarousel(records, dense, room, tabletRoom),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _petCarousel(
    List<DashboardPet> pets,
    bool dense,
    double room,
    double tabletRoom,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final showSpecies = !dense && constraints.maxWidth >= 300;
      final spacing = dense ? 6.0 : 8.0;
      final width = switch (pets.length) {
        _ when pets.length > 1 && scaler.scale(13) > 16.25 =>
          constraints.maxWidth * .78,
        1 => constraints.maxWidth,
        2 => (constraints.maxWidth - spacing) / 2,
        _ => (constraints.maxWidth - spacing * 2) / 2.24,
      };
      final imageSize = (dense ? 26.0 : 32.0) + 12 * room + 16 * tabletRoom;
      final textHeight =
          scaler.scale(13) * 2.4 + (showSpecies ? scaler.scale(11) * 1.3 : 0);
      final height = math.max(
        48.0,
        math.max(imageSize, textHeight) + 12 + 8 * room + 12 * tabletRoom,
      );

      return SizedBox(
        height: height,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices,
              PointerDeviceKind.mouse,
            },
          ),
          child: ListView.separated(
            key: const PageStorageKey('dashboard-pet-carousel'),
            scrollDirection: Axis.horizontal,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            itemCount: pets.length,
            separatorBuilder: (_, _) => SizedBox(width: spacing),
            itemBuilder: (context, index) {
              final pet = pets[index];
              return SizedBox(
                key: ValueKey('dashboard-pet-${pet.id}'),
                width: width,
                child: _petPreview(pet, imageSize, showSpecies),
              );
            },
          ),
        ),
      );
    },
  );

  Widget _petPreview(DashboardPet pet, double imageSize, bool showSpecies) {
    return _surface(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      onTap: () => onOpenPet(pet.id),
      child: Semantics(
        button: true,
        child: Row(
          children: [
            PetPortrait(
              photoUrl: pet.photoUrl,
              size: imageSize,
              background: PawLinkStyle.blue,
              iconSize: 19,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pet.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (showSpecies && pet.species.isNotEmpty)
                    Text(
                      pet.species,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PawLinkStyle.appDetail.copyWith(
                        fontSize: 11,
                        height: 1.15,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reminderSummary(
    bool dense,
    int limit,
    double tabletRoom,
    bool short,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _sectionHeading(
        'Upcoming Reminders',
        'View all reminders',
        DashboardDestination.reminders,
        compact: short,
      ),
      StreamBuilder<List<Map<String, dynamic>>>(
        stream: reminders,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Text(
              'Unable to load reminders.',
              style: TextStyle(color: PawLinkStyle.warning),
            );
          }
          if (!snapshot.hasData && reminders != null) {
            return const LinearProgressIndicator(
              semanticsLabel: 'Loading reminders',
            );
          }
          final upcoming = [
            for (final reminder
                in snapshot.data ?? const <Map<String, dynamic>>[])
              if ((reminder['status'] ?? 'upcoming') == 'upcoming')
                if (reminderEventTimestamp(reminder)?.toDate()
                    case final DateTime date)
                  (reminder: reminder, date: date),
          ]..sort((a, b) => a.date.compareTo(b.date));
          if (upcoming.isEmpty) {
            return _surface(
              color: PawLinkStyle.mist,
              padding: const EdgeInsets.all(10),
              child: const Text(
                'No upcoming reminders.',
                style: PawLinkStyle.appDetail,
              ),
            );
          }

          final visible = upcoming.take(limit);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, item) in visible.indexed) ...[
                if (index > 0) SizedBox(height: 6 + 6 * tabletRoom),
                _reminderCard(
                  context,
                  item.reminder,
                  item.date,
                  dense,
                  tabletRoom,
                  short,
                ),
              ],
            ],
          );
        },
      ),
    ],
  );

  Widget _sectionHeading(
    String title,
    String tooltip,
    DashboardDestination route, {
    bool compact = false,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: PawLinkStyle.title.copyWith(fontSize: compact ? 11 : 16),
        ),
      ),
      TextButton(
        key: ValueKey(tooltip),
        style: compact
            ? TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                minimumSize: const Size(48, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 10),
              )
            : null,
        onPressed: () => onOpen(route),
        child: Semantics(
          label: tooltip,
          excludeSemantics: true,
          child: const Text('View all'),
        ),
      ),
    ],
  );

  Widget _reminderCard(
    BuildContext context,
    Map<String, dynamic> data,
    DateTime date,
    bool dense,
    double tabletRoom,
    bool short,
  ) {
    final locale = MaterialLocalizations.of(context);
    final dateLabel = locale.formatMediumDate(date);
    final timeLabel = locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final now = DateTime.now();
    final days = reminderCalendarDaysUntil(date, now);
    final due = date.isBefore(now)
        ? 'Overdue'
        : switch (days) {
            0 => 'Today',
            1 => 'Tomorrow',
            _ => '$days days left',
          };
    final icon = switch (data['type']) {
      'Vaccination' => Icons.vaccines_outlined,
      'Vet Appointment' => Icons.medical_services_outlined,
      'Medication' => Icons.medication_outlined,
      'Grooming' => Icons.content_cut_outlined,
      _ => Icons.notifications_active_outlined,
    };

    return _surface(
      padding: EdgeInsets.symmetric(
        horizontal: 9 + 8 * tabletRoom,
        vertical: (dense ? 4 : 7) + 12 * tabletRoom,
      ),
      onTap: () => onOpen(DashboardDestination.reminders),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                CircleAvatar(
                  radius: (dense ? 15 : 20) + 6 * tabletRoom,
                  backgroundColor: PawLinkStyle.mist,
                  child: Icon(
                    icon,
                    size: (dense ? 16 : 20) + 5 * tabletRoom,
                    color: PawLinkStyle.midnight,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (data['title'] ?? 'Untitled Reminder').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14 + 2 * tabletRoom,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        (data['petName'] ?? 'Unknown Pet').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PawLinkStyle.appDetail.copyWith(
                          fontSize: 12,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * .34,
                  ),
                  child: Text(
                    due,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 12,
                      color: PawLinkStyle.warning,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  size: 17,
                  color: PawLinkStyle.secondaryText,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              left: (dense ? 38 : 48) + 12 * tabletRoom,
              top: 2,
            ),
            child: Text(
              '$dateLabel at $timeLabel',
              maxLines: short ? 1 : null,
              overflow: short ? TextOverflow.ellipsis : null,
              style: PawLinkStyle.appDetail.copyWith(
                fontSize: short ? 10 : 11,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(
    bool dense,
    bool largeText,
    double room,
    bool portrait,
    double tabletRoom,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final spacing = (dense ? 6.0 : 8.0) + 7 * room;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final minWidth = (dense ? 138 : 150) * scale;
      final columns = math.min(
        portrait ? 2 : 4,
        math.max(
          1,
          ((constraints.maxWidth + spacing) / (minWidth + spacing)).floor(),
        ),
      );
      // Keep the four shortcuts balanced when only three columns would fit.
      final perRow = columns == 3 ? 2 : columns;
      final width = (constraints.maxWidth - spacing * (perRow - 1)) / perRow;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final action in _quickActions)
            SizedBox(
              width: width,
              child: _surface(
                color: action.color,
                borderColor:
                    action.destination == DashboardDestination.lostPetMode
                    ? PawLinkStyle.warning.withValues(alpha: .42)
                    : PawLinkStyle.outline,
                padding: EdgeInsets.symmetric(
                  horizontal: (dense ? 7 : 9) + 3 * room + 9 * tabletRoom,
                  vertical: (dense ? 5 : 8) + 6 * room,
                ),
                minHeight: (dense ? 48 : 56) + 24 * room + 44 * tabletRoom,
                onTap: () => onOpen(action.destination),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: (dense ? 13 : 16) + 4 * room + 6 * tabletRoom,
                      backgroundColor:
                          action.destination == DashboardDestination.addPet
                          ? PawLinkStyle.butter
                          : PawLinkStyle.midnight,
                      child: Icon(
                        action.icon,
                        size: (dense ? 15 : 18) + 4 * room + 5 * tabletRoom,
                        color: action.destination == DashboardDestination.addPet
                            ? PawLinkStyle.midnight
                            : PawLinkStyle.ivory,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            action.title,
                            style: TextStyle(
                              fontSize: (dense ? 11 : 13) + 2 * tabletRoom,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (!dense && !largeText)
                            Text(
                              action.subtitle,
                              style: PawLinkStyle.appDetail.copyWith(
                                fontSize: 12,
                                height: 1.2,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  static const _quickActions = [
    (
      destination: DashboardDestination.addPet,
      title: 'Add Pet',
      subtitle: 'Register a pet',
      icon: Icons.add,
      color: PawLinkStyle.card,
    ),
    (
      destination: DashboardDestination.qrCode,
      title: 'QR Code',
      subtitle: 'View pet QR',
      icon: Icons.qr_code_rounded,
      color: PawLinkStyle.mist,
    ),
    (
      destination: DashboardDestination.lostPetMode,
      title: 'Lost Pet Mode',
      subtitle: 'Manage lost status',
      icon: Icons.notifications_active_outlined,
      color: PawLinkStyle.coral,
    ),
    (
      destination: DashboardDestination.foundPetReports,
      title: 'Found Pet Reports',
      subtitle: 'Finder reports',
      icon: Icons.mark_email_unread_outlined,
      color: PawLinkStyle.mist,
    ),
  ];

  Widget _surface({
    required Widget child,
    required EdgeInsets padding,
    Color color = Colors.white,
    Color borderColor = PawLinkStyle.outline,
    double minHeight = 48,
    VoidCallback? onTap,
  }) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: PawLinkStyle.cardRadius,
      side: BorderSide(color: borderColor),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: PawLinkStyle.cardRadius,
      child: Container(
        constraints: BoxConstraints(minHeight: onTap == null ? 0 : minHeight),
        alignment: Alignment.centerLeft,
        padding: padding,
        child: child,
      ),
    ),
  );
}
