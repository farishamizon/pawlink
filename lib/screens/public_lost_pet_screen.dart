import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PublicLostPetScreen extends StatelessWidget {
  final String petName;
  final String petId;
  final String species;
  final String breed;

  const PublicLostPetScreen({
    super.key,
    required this.petName,
    required this.petId,
    required this.species,
    required this.breed,
  });

  static const Color green = PawLinkStyle.midnight;
  static const Color red = Color(0xFFE94B5B);
  static const Color lightRed = PawLinkStyle.coral;

  // Dummy contact for UI preview only.
  static const String demoContact = '+60 12-000 0000';

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: PawLinkStyle.secondaryText,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _copyContact(BuildContext context) {
    Clipboard.setData(
      const ClipboardData(text: demoContact),
    );

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Demo contact copied to clipboard.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.coral,
        centerTitle: true,
        title: const Text(
          'Pet Information',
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
            children: [
              // LOST PET ALERT
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: lightRed,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: red.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 40,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.warning_amber_rounded,
                        color: red,
                        size: 43,
                      ),
                    ),
                    const SizedBox(height: 15),
                    const Text(
                      'LOST PET ALERT',
                      style: TextStyle(
                        color: red,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      '$petName has been reported missing.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text(
                      'If you have found this pet, please contact the owner using the emergency contact below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: PawLinkStyle.secondaryText,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // PET PROFILE
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: PawLinkStyle.outline,
                  ),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 38,
                      backgroundColor: PawLinkStyle.coral,
                      child: Icon(
                        Icons.pets,
                        color: green,
                        size: 39,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      petName,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      breed,
                      style: const TextStyle(
                        color: PawLinkStyle.secondaryText,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 17),
                    const Divider(),
                    _infoRow('Pet Name', petName),
                    const Divider(height: 1),
                    _infoRow('Species', species),
                    const Divider(height: 1),
                    _infoRow('Breed', breed),
                    const Divider(height: 1),
                    _infoRow('Pet ID', petId),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // EMERGENCY CONTACT
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: PawLinkStyle.coral,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: green.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.contact_phone_outlined,
                          color: green,
                          size: 25,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Emergency Contact',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'DEMO CONTACT ONLY',
                      style: TextStyle(
                        color: PawLinkStyle.secondaryText,
                        fontSize: 11,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text(
                      demoContact,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: green,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => _copyContact(context),
                        icon: const Icon(
                          Icons.copy_outlined,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'Copy Contact Number',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: green,
                          padding: const EdgeInsets.symmetric(
                            vertical: 15,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: PawLinkStyle.cardRadius,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // PRIVACY NOTICE
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: PawLinkStyle.outline,
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      color: green,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Only the emergency contact approved by the owner should be disclosed while Lost Pet Mode is active. Other private information remains protected.',
                        style: TextStyle(
                          fontSize: 12,
                          color: PawLinkStyle.secondaryText,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 23),

              const Text(
                'Powered by PawLink',
                style: TextStyle(
                  fontSize: 12,
                  color: PawLinkStyle.secondaryText,
                ),
              ),

              const SizedBox(height: 15),
            ],
          ),
        ),
      ),
    );
  }
}
