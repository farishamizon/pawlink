import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../firebase_environment.dart';
import 'qr_code_screen.dart';

class SelectPetQRScreen extends StatelessWidget {
  const SelectPetQRScreen({super.key});

  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.mist;

  void _openQR(
    BuildContext context,
    String petName,
    String petId,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => QRCodeScreen(
          petName: petName,
          petId: petId,
        ),
      ),
    );
  }

  Widget _petCard(
    BuildContext context, {
    required String name,
    required String petId,
    required String breed,
    required String photoUrl,
  }) {
    return InkWell(
      onTap: () => _openQR(context, name, petId),
      borderRadius: PawLinkStyle.cardRadius,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: PawLinkStyle.cardRadius,
          border: Border.all(color: PawLinkStyle.outline),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: lightGreen,
              child: ClipOval(
                child: photoUrl.isNotEmpty
                    ? Image.network(
                        photoUrl,
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return const Icon(
                            Icons.pets,
                            color: green,
                            size: 30,
                          );
                        },
                      )
                    : const Icon(
                        Icons.pets,
                        color: green,
                        size: 30,
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    breed,
                    style: const TextStyle(
                      color: PawLinkStyle.secondaryText,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Pet ID: $petId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: green,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.qr_code_rounded,
              color: green,
              size: 27,
            ),
            const SizedBox(width: 5),
            const Icon(
              Icons.chevron_right,
              color: PawLinkStyle.secondaryText,
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: PawLinkStyle.outline),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.pets,
            color: green,
            size: 45,
          ),
          SizedBox(height: 14),
          Text(
            'No Pets Registered',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Register a pet first to view its unique QR code.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: PawLinkStyle.secondaryText,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Select Pet',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: PawLinkScrollBody(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: PawLinkStyle.cardRadius,
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.qr_code_2_rounded,
                      color: green,
                      size: 38,
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose Your Pet',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Select a pet to view its unique QR code.',
                            style: TextStyle(
                              fontSize: 12,
                              color: PawLinkStyle.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 25),

              const Text(
                'My Pets',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 15),

              // LIVE AUTHENTICATION AND FIRESTORE DATA
              StreamBuilder<User?>(
                stream: FirebaseAuth.instance.authStateChanges(),
                builder: (context, authSnapshot) {
                  if (authSnapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(color: green),
                    );
                  }

                  if (authSnapshot.hasError) {
                    return const Center(
                      child: Text('Unable to verify login session.'),
                    );
                  }

                  final user = authSnapshot.data;

                  if (user == null) {
                    return const Center(
                      child: Text('Please log in to view your pets.'),
                    );
                  }

                  return StreamBuilder<
                      QuerySnapshot<Map<String, dynamic>>>(
                    key: ValueKey(user.uid),
                    stream: FirebaseFirestore.instance
                        .collection('pets')
                        .where('ownerId', isEqualTo: user.uid)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(
                          child: Text(
                            'Unable to load pets. Please try again.',
                            style: TextStyle(color: Colors.red),
                          ),
                        );
                      }

                      if (!snapshot.hasData) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(25),
                            child: CircularProgressIndicator(
                              color: green,
                            ),
                          ),
                        );
                      }

                      final pets = snapshot.data!.docs.where((doc) {
                        final data = doc.data();

                        return data['ownerId'] == user.uid &&
                          data['deletionStatus'] != 'deleting';
                      }).toList();

                      pets.sort((a, b) {
                        final aName =
                            (a.data()['name'] ?? '').toString();
                        final bName =
                            (b.data()['name'] ?? '').toString();

                        return aName.toLowerCase().compareTo(
                              bName.toLowerCase(),
                            );
                      });

                      if (pets.isEmpty) {
                        return _emptyState();
                      }

                      return Column(
                        children: pets.map((doc) {
                          final data = doc.data();

                          final name =
                              (data['name'] ?? 'Unnamed Pet')
                                  .toString();

                          final breed =
                              (data['breed'] ??
                                      data['species'] ??
                                      'Unknown Breed')
                                  .toString();

                          final photoUrl = petPhotoUrl(
                            (data['photoUrl'] ?? '').toString(),
                          );

                          return _petCard(
                            context,
                            name: name,
                            petId: doc.id,
                            breed: breed,
                            photoUrl: photoUrl,
                          );
                        }).toList(),
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 15),

              Center(
                child: Text(
                  'Each pet has its own unique QR code.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: PawLinkStyle.secondaryText,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
