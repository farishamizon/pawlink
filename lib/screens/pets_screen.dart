import 'pet_portrait.dart';
import '../theme/pawlink_style.dart';
import 'package:flutter/material.dart';

import 'pet_profile_screen.dart';
import 'add_pet_screen.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../firebase_environment.dart';

class PetsScreen extends StatelessWidget {
  const PetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const green = PawLinkStyle.midnight;
    const lightGreen = PawLinkStyle.mist;

    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'My Pets',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AddPetScreen()),
              );
            },
            icon: const Icon(Icons.add_circle_outline, color: green, size: 28),
          ),
        ],
      ),

      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),

child: PawLinkScrollBody(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [

              const SizedBox(height: 15),

              const Text(
                'Your furry family 🐾',
                style: TextStyle(fontSize: 16, color: PawLinkStyle.secondaryText),
              ),

              const SizedBox(height: 25),

              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseAuth.instance.currentUser == null
                    ? null
                    : FirebaseFirestore.instance
                          .collection('pets')
                          .where(
                            'ownerId',
                            isEqualTo: FirebaseAuth.instance.currentUser!.uid,
                          )
                          .snapshots(),
                builder: (context, snapshot) {
                  if (FirebaseAuth.instance.currentUser == null) {
                    return const Center(
                      child: Text('Please log in to view your pets.'),
                    );
                  }

                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Unable to load pets. Please try again.'),
                    );
                  }

                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final pets = snapshot.data!.docs;

                  if (pets.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 30),
                        child: Text('No pets yet. Add your first pet! 🐾'),
                      ),
                    );
                  }

                  return Column(
                    children: pets.map((pet) {
                      final data = pet.data();

                      final name = (data['name'] ?? '').toString();
                      final species = (data['species'] ?? '').toString();
                      final breed = (data['breed'] ?? '').toString();
                      final photoUrl = petPhotoUrl(
                        (data['photoUrl'] ?? '').toString(),
                      );

                      final dobText = (data['dateOfBirth'] ?? '').toString();
                      String age = 'Age not specified';

                      final parts = dobText.split('/');
                      if (parts.length == 3) {
                        final day = int.tryParse(parts[0]);
                        final month = int.tryParse(parts[1]);
                        final year = int.tryParse(parts[2]);

                        if (day != null && month != null && year != null) {
                          final dob = DateTime(year, month, day);
                          final now = DateTime.now();

                          if (!dob.isAfter(now) &&
                              dob.day == day &&
                              dob.month == month &&
                              dob.year == year) {
                            var years = now.year - dob.year;
                            if (now.month < dob.month ||
                                (now.month == dob.month && now.day < dob.day)) {
                              years--;
                            }
                            age = years == 1
                                ? '1 year old'
                                : '$years years old';
                          }
                        }
                      }

                      final isCat = species == 'Cat';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _PetCard(
                          name: name,
                          type: species,
                          breed: breed,
                          age: age,
                          photoUrl: photoUrl,
                          color: isCat ? PawLinkStyle.plum : green,
                          backgroundColor: isCat
                              ? PawLinkStyle.lavender
                              : lightGreen,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    PetProfileScreen(petId: pet.id),
                              ),
                            );
                          },
                        ),
                      );
                    }).toList(),
                  );
                },
              ),

              const SizedBox(height: 25),

              // ADD PET
              SizedBox(
                width: double.infinity,
                height: 58,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const AddPetScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add, color: green),
                  label: const Text(
                    'Add New Pet',
                    style: TextStyle(
                      color: green,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: green, width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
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
}
}


class _PetCard extends StatelessWidget {
  final String name;
  final String type;
  final String breed;
  final String age;
  final String photoUrl;
  final Color color;
  final Color backgroundColor;
  final VoidCallback onTap;

  const _PetCard({
    required this.name,
    required this.type,
    required this.breed,
    required this.age,
    required this.photoUrl,
    required this.color,
    required this.backgroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: PawLinkStyle.cardRadius,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: PawLinkStyle.cardRadius,
          border: Border.all(color: PawLinkStyle.outline),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            PetPortrait(
              photoUrl: photoUrl,
              size: 72,
              background: backgroundColor,
              iconColor: color,
              iconSize: 34,
            ),

            const SizedBox(width: 18),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: PawLinkStyle.title,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '$type • $breed',
                    style: PawLinkStyle.appDetail,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    age,
                    style: PawLinkStyle.appDetail,
                  ),
                ],
              ),
            ),

            const Icon(Icons.chevron_right, color: PawLinkStyle.secondaryText),
          ],
        ),
      ),
    );
  }
}
