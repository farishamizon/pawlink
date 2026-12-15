import 'pet_portrait.dart';
import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';

import 'health_records_screen.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'qr_code_screen.dart';
import 'add_pet_screen.dart';

import 'package:cloud_functions/cloud_functions.dart';

import '../firebase_environment.dart';

class PetProfileScreen extends StatefulWidget {
  final String petId;

  const PetProfileScreen({super.key, required this.petId});

  static const pawGreen = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.mist;

  @override
  State<PetProfileScreen> createState() => _PetProfileScreenState();
}

class _PetProfileScreenState extends State<PetProfileScreen> {
  bool _isDeleting = false;

  static const pawGreen = PetProfileScreen.pawGreen;

  String get petId => widget.petId;

  String calculateAge(String dobText) {
    final parts = dobText.split('/');

    if (parts.length != 3) return 'Age not specified';

    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);

    if (day == null || month == null || year == null) {
      return 'Age not specified';
    }

    final dob = DateTime(year, month, day);
    final now = DateTime.now();

    if (dob.year != year ||
        dob.month != month ||
        dob.day != day ||
        dob.isAfter(now)) {
      return 'Age not specified';
    }

    int years = now.year - dob.year;

    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      years--;
    }

    return years == 1 ? '1 year old' : '$years years old';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.ivory,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Pet Profile',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: pawGreen),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            onPressed: () {
              // Edit profile later
            },
            icon: const Icon(Icons.edit_outlined, color: pawGreen),
          ),
        ],
      ),

      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('pets')
            .doc(petId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Unable to load pet profile.'));
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (!snapshot.data!.exists) {
            return const Center(child: Text('Pet not found.'));
          }

          final pet = snapshot.data!.data()!;
          final name = (pet['name'] ?? '').toString();
          final breed = (pet['breed'] ?? '').toString();
          final photoUrl = petPhotoUrl((pet['photoUrl'] ?? '').toString());
          final species = (pet['species'] ?? '').toString();
          final gender = (pet['gender'] ?? '').toString();
          final dob = (pet['dateOfBirth'] ?? '').toString();
          final microchip = (pet['microchipId'] ?? '').toString();
          final description = (pet['description'] ?? '').toString();
          final weight = pet['weightKg'];
          final age = calculateAge(dob);

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                PawLinkStyle.inset,
                10,
                PawLinkStyle.inset,
                30,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(PawLinkStyle.gap),
                        decoration: const BoxDecoration(
                          color: PawLinkStyle.mist,
                          borderRadius: PawLinkStyle.cardRadius,
                        ),
                        child: Row(
                          children: [
                            PetPortrait(
                              photoUrl: photoUrl,
                              size: 100,
                              background: Colors.white,
                              iconColor: pawGreen,
                              iconSize: 48,
                            ),

                            const SizedBox(width: 20),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name,
                                          style: PawLinkStyle.appHeadline,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        gender.toLowerCase() == 'female'
                                            ? Icons.female
                                            : Icons.male,
                                        size: 20,
                                        color: gender.toLowerCase() == 'female'
                                            ? Colors.pink
                                            : Colors.blue,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    breed,
                                    style: TextStyle(
                                      color: PawLinkStyle.secondaryText,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 12),

                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      _SmallTag(
                                        icon: Icons.cake_outlined,
                                        text: age,
                                      ),
                                      _SmallTag(
                                        icon: Icons.monitor_weight_outlined,
                                        text: weight == null
                                            ? 'Not specified'
                                            : '$weight kg',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: PawLinkStyle.inset),

                      // BASIC INFORMATION
                      _SectionCard(
                        title: 'Basic Information',
                        icon: Icons.info_outline,
                        child: Column(
                          children: [
                            _InfoRow(
                              icon: Icons.pets,
                              label: 'Species',
                              value: species,
                            ),
                            const _Divider(),
                            _InfoRow(
                              icon: Icons.category_outlined,
                              label: 'Breed',
                              value: breed,
                            ),
                            const _Divider(),
                            _InfoRow(
                              icon: gender.toLowerCase() == 'female'
                                  ? Icons.female
                                  : Icons.male,
                              label: 'Gender',
                              value: gender,
                            ),
                            const _Divider(),
                            _InfoRow(
                              icon: Icons.calendar_month_outlined,
                              label: 'Date of Birth',
                              value: dob.isEmpty ? 'Not specified' : dob,
                            ),
                            const _Divider(),
                            _InfoRow(
                              icon: Icons.memory_outlined,
                              label: 'Microchip ID',
                              value: microchip.isEmpty
                                  ? 'Not specified'
                                  : microchip,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // ABOUT PET
                      _SectionCard(
                        title: 'About $name',
                        icon: Icons.description_outlined,
                        child: Text(
                          description.trim().isEmpty
                              ? 'No description added yet.'
                              : description,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: PawLinkStyle.secondaryText,
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // HEALTH RECORD BUTTON
                      InkWell(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  HealthRecordsScreen(petId: petId),
                            ),
                          );
                        },
                        borderRadius: PawLinkStyle.cardRadius,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 17,
                          ),
                          decoration: BoxDecoration(
                            color: PawLinkStyle.blue,
                            borderRadius: PawLinkStyle.cardRadius,
                            border: Border.all(color: PawLinkStyle.outline),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.description_outlined, color: pawGreen),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'View Health Records',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_right, color: PawLinkStyle.secondaryText),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      InkWell(
                        borderRadius: PawLinkStyle.cardRadius,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => HealthRecordsScreen(
                              petId: petId,
                              diaryOnly: true,
                            ),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 17,
                          ),
                          decoration: BoxDecoration(
                            color: PawLinkStyle.lavender,
                            borderRadius: PawLinkStyle.cardRadius,
                            border: Border.all(color: PawLinkStyle.outline),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.menu_book_outlined, color: pawGreen),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Pet Diary',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_right, color: PawLinkStyle.secondaryText),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // PET QR CODE BUTTON
                      InkWell(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  QRCodeScreen(petId: petId, petName: name),
                            ),
                          );
                        },
                        borderRadius: PawLinkStyle.cardRadius,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 17,
                          ),
                          decoration: BoxDecoration(
                            color: PawLinkStyle.mist,
                            borderRadius: PawLinkStyle.cardRadius,
                            border: Border.all(color: PawLinkStyle.outline),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.qr_code_2, color: pawGreen),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'View Pet QR Code',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_right, color: PawLinkStyle.secondaryText),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // EDIT PROFILE
                      SizedBox(
                        width: double.infinity,
                        height: 55,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    AddPetScreen(petId: petId),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: Colors.white,
                          ),
                          label: const Text(
                            'Edit Profile',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: PawLinkStyle.primaryButton,
                        ),
                      ),

                      const SizedBox(height: 12),

                      // DELETE PET BUTTON
                      SizedBox(
                        width: double.infinity,
                        height: 55,
                        child: OutlinedButton.icon(
                          onPressed: _isDeleting
                              ? null
                              : () async {
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (dialogContext) => AlertDialog(
                                      title: const Text('Delete Pet?'),
                                      content: Text(
                                        'Are you sure you want to permanently delete $name? '
                                        'All related pet records, reminders, QR access, '
                                        'and profile photos will be removed. '
                                        'This action cannot be undone.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(
                                            dialogContext,
                                            false,
                                          ),
                                          child: const Text('Cancel'),
                                        ),
                                        TextButton(
                                          onPressed: () => Navigator.pop(
                                            dialogContext,
                                            true,
                                          ),
                                          child: const Text(
                                            'Delete',
                                            style: TextStyle(color: Colors.red),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );

                                  if (!context.mounted || confirmed != true) {
                                    return;
                                  }

                                  setState(() {
                                    _isDeleting = true;
                                  });

                                  try {
                                    final callable =
                                        FirebaseFunctions.instanceFor(
                                          region: 'asia-southeast1',
                                        ).httpsCallable(
                                          'deletePet',
                                          options: HttpsCallableOptions(
                                            timeout: const Duration(
                                              minutes: 10,
                                            ),
                                          ),
                                        );

                                    final result = await callable.call({
                                      'petId': petId,
                                    });

                                    final data = Map<String, dynamic>.from(
                                      result.data as Map,
                                    );

                                    if (data['success'] != true) {
                                      throw Exception(
                                        'Pet deletion was not confirmed.',
                                      );
                                    }

                                    if (!context.mounted) return;

                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '$name deleted successfully.',
                                        ),
                                        backgroundColor: pawGreen,
                                      ),
                                    );

                                    Navigator.pop(context);
                                  } on FirebaseFunctionsException catch (
                                    error
                                  ) {
                                    if (!context.mounted) return;

                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          error.message ?? 'Unable to delete pet. Please try again later.',
                                        ),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  } catch (error) {
                                    if (!context.mounted) return;

                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Unable to confirm deletion. '
                                          'Please check the pet list before retrying.',
                                        ),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  } finally {
                                    if (mounted) {
                                      setState(() {
                                        _isDeleting = false;
                                      });
                                    }
                                  }
                                },
                          icon: _isDeleting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.red,
                                  ),
                                )
                              : const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                          label: Text(
                            _isDeleting ? 'Deleting Pet...' : 'Delete Pet',
                            style: const TextStyle(
                              color: Colors.red,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.red),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: PawLinkStyle.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 2),
              Icon(icon, size: 18, color: PetProfileScreen.pawGreen),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: PetProfileScreen.pawGreen,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 18, color: PetProfileScreen.pawGreen),
          const SizedBox(width: 12),
          Text(
            label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const Spacer(),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(fontSize: 13, color: PawLinkStyle.secondaryText),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, color: PawLinkStyle.outline);
  }
}

class _SmallTag extends StatelessWidget {
  final IconData icon;
  final String text;

  const _SmallTag({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: PetProfileScreen.lightGreen,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: PetProfileScreen.pawGreen),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              color: PetProfileScreen.pawGreen,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
