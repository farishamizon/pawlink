import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'public_lost_pet_screen.dart';

class LostPetActiveScreen extends StatelessWidget {
  final String petName;

  const LostPetActiveScreen({
    super.key,
    required this.petName,
  });

  static const Color green = PawLinkStyle.midnight;
  static const Color red = Color(0xFFE74C5B);
  static const Color lightRed = PawLinkStyle.coral;

  void _showDemoMessage(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Demo only. Lost Pet Mode is not connected to Firebase yet.',
        ),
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
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Lost Pet Mode',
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
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: lightRed,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: red.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 42,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.notifications_active_outlined,
                        color: red,
                        size: 43,
                      ),
                    ),
                    const SizedBox(height: 15),
                    const Text(
                      'Lost Pet Mode Active',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: red,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '$petName is marked as missing.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Your approved emergency contact can be shown to public finders when they scan your pet QR code.',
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

              const SizedBox(height: 25),

              const Text(
                'Missing Pet',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 13),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: PawLinkStyle.outline),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: PawLinkStyle.coral,
                      child: Icon(
                        Icons.pets,
                        color: green,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            petName,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Lost Pet Alert',
                            style: TextStyle(
                              color: red,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: red,
                      size: 27,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 25),

              const Row(
                children: [
                  Icon(Icons.visibility_outlined, color: green),
                  SizedBox(width: 10),
                  Text(
                    'Public Information Disclosure',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 13),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: PawLinkStyle.outline),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.check_circle_outline, color: green),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Emergency Contact: Eligible for Disclosure',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 13),
                    Text(
                      'When Lost Pet Mode is active, public finders may view only the emergency contact details that the owner has approved.',
                      style: TextStyle(
                        fontSize: 12,
                        color: PawLinkStyle.secondaryText,
                        height: 1.6,
                      ),
                    ),
                    SizedBox(height: 15),
                    Divider(),
                    SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.shield_outlined, color: green),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Other private information remains protected.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => PublicLostPetScreen(
        petName: petName,
        petId: petName == 'Luna' ? 'pet002' : 'pet001',
        species: petName == 'Luna' ? 'Cat' : 'Dog',
        breed: petName == 'Luna'
            ? 'Domestic Shorthair'
            : 'Golden Retriever',
      ),
    ),
  );
},
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text('Preview Public Lost Pet Page'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: green,
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    side: const BorderSide(color: green),
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 13),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showDemoMessage(context),
                  icon: const Icon(
                    Icons.check_circle_outline,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Deactivate Lost Pet Mode',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: red,
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 18),

              const Center(
                child: Text(
                  'Prototype preview only. No pet status has been changed.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: PawLinkStyle.secondaryText,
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
