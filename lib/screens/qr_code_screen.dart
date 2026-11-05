
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'public_pet_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class QRCodeScreen extends StatelessWidget {
  final String petName;
  final String petId;

  const QRCodeScreen({
    super.key,
    this.petName = 'Milo',
    this.petId = 'pet001',
  });

  static const green = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

  Future<String> generatePublicId() async {
    final firestore = FirebaseFirestore.instance;

    final petRef = firestore.collection('pets').doc(petId);

    return firestore.runTransaction<String>((transaction) async {
      final petSnapshot = await transaction.get(petRef);

      if (!petSnapshot.exists) {
        throw Exception('Pet not found.');
      }

      final pet = petSnapshot.data()!;
      final existingId = pet['publicId'];

      if (existingId is String && existingId.isNotEmpty) {
        return existingId;
      }

      final publicId = firestore.collection('publicPets').doc().id;

      transaction.update(petRef, {
        'publicId': publicId,
      });

      return publicId;
    });
  }





Future<void> createPublicPetProfile() async {
  final user = FirebaseAuth.instance.currentUser;

  if (user == null) {
    throw Exception('Please log in first.');
  }

  final firestore = FirebaseFirestore.instance;
  final petRef = firestore.collection('pets').doc(petId);

  final petSnapshot = await petRef.get();

  if (!petSnapshot.exists) {
    throw Exception('Pet not found.');
  }

  final pet = petSnapshot.data()!;

  if (pet['ownerId'] != user.uid) {
    throw Exception('You are not the owner of this pet.');
  }

  final publicId = await generatePublicId();

  final linkRef = firestore.collection('publicPetLinks').doc(publicId);
  final publicRef = firestore.collection('publicPets').doc(publicId);

  // Create private mapping and public profile together.
  final batch = firestore.batch();

  batch.set(linkRef, {
    'petId': petId,
  });

  batch.set(publicRef, {
    'name': pet['name'],
    'species': pet['species'],
    'breed': pet['breed'],
    'gender': pet['gender'],
    'lostPetMode': false,
  });

  await batch.commit();
}




  @override
  Widget build(BuildContext context) {
    // Development-only URL. Replace with real public endpoint later.
    final petStream = FirebaseFirestore.instance
    .collection('pets')
    .doc(petId)
    .snapshots();

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Pet QR Code',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Color(0xFF222222),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.pets,
                      color: green,
                      size: 35,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Your Pet\'s Digital Identity',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Keep your pet connected and identifiable with a unique QR code.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 25),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 26,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.grey.shade200,
                  ),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 33,
                      backgroundColor: lightGreen,
                      child: Icon(
                        Icons.pets,
                        color: green,
                        size: 35,
                      ),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      petName,
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      'Pet ID: $petId',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.grey,
                      ),
                    ),

                    const SizedBox(height: 23),

                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: green,
                          width: 1.5,
                        ),
                      ),

child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
  stream: petStream,
  builder: (context, snapshot) {
    if (snapshot.hasError) {
      return const Text('Unable to load QR Code.');
    }

    if (!snapshot.hasData) {
      return const CircularProgressIndicator();
    }

    final pet = snapshot.data!.data();
    final publicId = pet?['publicId'];

    if (publicId is! String || publicId.isEmpty) {
      return const Text('Public QR ID not available.');
    }

    // Public URL for QR code scanning.
final qrData = 'https://pawlink-29be6.web.app/pet/$publicId';

    return QrImageView(
      data: qrData,
      version: QrVersions.auto,
      size: 230,
      backgroundColor: Colors.white,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Color(0xFF222222),
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Color(0xFF222222),
      ),
    );
  },
),

                    ),

                    const SizedBox(height: 16),

                    const Text(
                      'Scan to view pet information',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 5),

                    const Text(
                      'This QR code identifies your pet without exposing private owner information.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Share QR will be implemented later.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share QR'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: green,
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                        ),
                        side: const BorderSide(color: green),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 12),

                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Save QR will be implemented later.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.download_outlined,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Save QR',
                        style: TextStyle(color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: green,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),
// TEMPORARY PUBLIC PAGE PREVIEW
SizedBox(
  width: double.infinity,
  child: OutlinedButton.icon(

onPressed: () async {
  final petSnapshot = await FirebaseFirestore.instance
      .collection('pets')
      .doc(petId)
      .get();

  if (!context.mounted) return;

  if (!petSnapshot.exists) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pet not found.')),
    );
    return;
  }

  final pet = petSnapshot.data()!;

  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => PublicPetScreen(
        petName: (pet['name'] ?? '').toString(),
        petId: petId,
        species: (pet['species'] ?? '').toString(),
        breed: (pet['breed'] ?? '').toString(),
      ),
    ),
  );
},

    icon: const Icon(Icons.visibility_outlined),
    label: const Text('Preview Public Pet Page'),
    style: OutlinedButton.styleFrom(
      foregroundColor: green,
      padding: const EdgeInsets.symmetric(vertical: 15),
      side: const BorderSide(color: green),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
      ),
    ),
  ),
),

const SizedBox(height: 16),

SizedBox(
  width: double.infinity,
  child: ElevatedButton.icon(
    onPressed: () async {
      try {
        await createPublicPetProfile();

        if (!context.mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Public pet profile created successfully!'),
          ),
        );
      } catch (e) {
        if (!context.mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
          ),
        );
      }
    },
    icon: const Icon(Icons.cloud_upload_outlined),
    label: const Text('Create Public Profile (TEST)'),
  ),
),

const SizedBox(height: 16),

              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.lock_outline,
                      color: green,
                      size: 22,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Privacy Protected: Emergency contact details are only disclosed when Lost Pet Mode is activated and verified.',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
