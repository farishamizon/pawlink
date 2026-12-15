import '../theme/pawlink_style.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'email_otp_screen.dart';

class LostPetModeScreen extends StatefulWidget {
  const LostPetModeScreen({super.key});

  @override
  State<LostPetModeScreen> createState() => _LostPetModeScreenState();
}

class _LostPetModeScreenState extends State<LostPetModeScreen> {
  static const Color green = PawLinkStyle.midnight;

  final FirebaseFirestore firestore = FirebaseFirestore.instance;
  final FirebaseFunctions functions =
      FirebaseFunctions.instanceFor(region: 'asia-southeast1');

  String? selectedPetId;
bool isRequesting = false;
bool isDeactivating = false;

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String errorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      return error.message ?? 'Unable to request verification code.';
    }

    return 'Something went wrong. Please try again.';
  }

  Future<void> requestOTP({
    required String petId,
    required String petName,
  }) async {
    if (isRequesting) return;

    setState(() => isRequesting = true);

    try {
      final callable = functions.httpsCallable('requestLostPetOTP');

      await callable.call<Map<String, dynamic>>({
        'petId': petId,
      });

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EmailOTPScreen(
            petId: petId,
            petName: petName,
          ),
        ),
      );
    } catch (error) {
      showMessage(errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => isRequesting = false);
      }
    }
  }

  Future<void> markAsFound({
  required String petId,
  required String petName,
}) async {
  if (isDeactivating || isRequesting) return;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Mark as Found?'),
      content: Text(
        'Has $petName been found?\n\n'
        'This will deactivate Lost Pet Mode and hide your '
        'emergency contact information from new public QR requests.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: green,
          ),
          child: const Text(
            'Confirm',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ],
    ),
  );

  if (confirmed != true || !mounted) return;

  setState(() => isDeactivating = true);

  try {
    final callable = functions.httpsCallable(
      'deactivateLostPetMode',
    );

    final result = await callable.call<Map<String, dynamic>>({
      'petId': petId,
    });

    if (result.data['success'] != true) {
      throw Exception('Unable to deactivate Lost Pet Mode.');
    }

    if (!mounted) return;

    showMessage('$petName has been marked as found!');
  } catch (error) {
    showMessage(errorMessage(error));
  } finally {
    if (mounted) {
      setState(() => isDeactivating = false);
    }
  }
}

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: Text('Please sign in to continue.'),
        ),
      );
    }

    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.coral,
        centerTitle: true,
        title: const Text(
          'Lost Pet Mode',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: firestore
            .collection('pets')
            .where('ownerId', isEqualTo: user.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load pets. Please try again.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: green),
            );
          }

          final pets = snapshot.data!.docs;

          if (pets.isEmpty) {
            return const Center(
              child: Text(
                'No pets found. Add a pet profile first.',
              ),
            );
          }

          final availableIds = pets.map((pet) => pet.id).toSet();

          final currentId =
              availableIds.contains(selectedPetId)
                  ? selectedPetId!
                  : pets.first.id;

          final selectedPet = pets.firstWhere(
            (pet) => pet.id == currentId,
          );

          final petData = selectedPet.data();
          final petName = (petData['name'] ?? 'Your pet').toString();
          final isLost = petData['lostMode'] == true;

          return PawLinkScrollBody(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: PawLinkStyle.coral,
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: Color(0xFFE74C5B),
                        size: 36,
                      ),
                      SizedBox(width: 15),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Keep Your Pet Safe',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Activate Lost Pet Mode when your pet goes missing.',
                              style: TextStyle(
                                fontSize: 13,
                                color: PawLinkStyle.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),

                const Text(
                  'Select Your Pet',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 12),

                DropdownButtonFormField<String>(
                  key: ValueKey(currentId),
                  initialValue: currentId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                  items: pets.map((pet) {
                    final name =
                        (pet.data()['name'] ?? 'Unnamed Pet').toString();

                    return DropdownMenuItem(
                      value: pet.id,
                      child: Text(name),
                    );
                  }).toList(),
                  onChanged: isRequesting
                      ? null
                      : (value) {
                          setState(() => selectedPetId = value);
                        },
                ),

                const SizedBox(height: 30),

                const Text(
                  'Current Status',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 12),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isLost
                        ? PawLinkStyle.coral
                        : PawLinkStyle.successSurface,
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isLost
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_outline,
                        color: isLost ? PawLinkStyle.warning : PawLinkStyle.success,
                        size: 34,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isLost ? 'Lost Pet Mode Active' : 'Normal Mode',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              isLost
                                  ? '$petName is currently reported missing.'
                                  : '$petName is currently marked as safe.',
                              style: const TextStyle(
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

                const SizedBox(height: 30),

                const Text(
                  'Information Disclosure',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 12),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: PawLinkStyle.cardRadius,
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.lock_outline, color: green),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isLost
                                  ? 'Lost status is publicly visible'
                                  : 'Owner Contact: Hidden',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isLost
                            ? 'Your pet is marked as lost. Approved emergency contact details may be displayed to public finders based on your sharing preferences.'
                            : 'Public QR scans display basic pet information. Activating Lost Pet Mode requires email verification.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: PawLinkStyle.secondaryText,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: (isRequesting || isDeactivating)
    ? null
    : isLost
        ? () => markAsFound(
              petId: currentId,
              petName: petName,
            )
        : () => requestOTP(
              petId: currentId,
              petName: petName,
            ),
                    icon: (isRequesting || isDeactivating)
    ? const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Colors.white,
        ),
      )
    : Icon(
        isLost
            ? Icons.check_circle_outline
            : Icons.notifications_active_outlined,
        color: Colors.white,
      ),
                    label: Text(
  isDeactivating
      ? 'Marking as Found...'
      : isRequesting
          ? 'Sending Verification Code...'
          : isLost
              ? 'Mark as Found'
              : 'Activate Lost Pet Mode',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isLost
    ? PawLinkStyle.warning
    : green,
disabledBackgroundColor: Colors.grey,
                      padding: const EdgeInsets.symmetric(vertical: 17),
                      shape: RoundedRectangleBorder(
                        borderRadius: PawLinkStyle.cardRadius,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                const Center(
                  child: Text(
                    'Email verification is required before activation.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: PawLinkStyle.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
