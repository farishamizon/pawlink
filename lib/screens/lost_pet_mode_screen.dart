
import 'package:flutter/material.dart';
import 'email_otp_screen.dart';
import 'lost_pet_active_screen.dart';

class LostPetModeScreen extends StatefulWidget {
  const LostPetModeScreen({super.key});

  @override
  State<LostPetModeScreen> createState() => _LostPetModeScreenState();
}

class _LostPetModeScreenState extends State<LostPetModeScreen> {
  static const Color green = Color(0xFF0F9D58);
  static const Color lightGreen = Color(0xFFF0F9F3);

  String selectedPet = 'Milo';

  final List<String> pets = ['Milo', 'Luna'];

  void _activateLostPetMode() {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => EmailOTPScreen(
        petName: selectedPet,
      ),
    ),
  );
}

  Widget _sectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, color: green, size: 22),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFBFA),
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
          'Lost Pet Mode',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Row(
                  children: [
                    CircleAvatar(
                      radius: 27,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.notifications_active_outlined,
                        color: Color(0xFFE74C5B),
                        size: 30,
                      ),
                    ),
                    SizedBox(width: 14),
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
                            'Activate Lost Pet Mode to help others contact you if your pet goes missing.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 26),

              _sectionTitle(Icons.pets, 'Select Your Pet'),

              const SizedBox(height: 13),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: selectedPet,
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down),
                    items: pets.map((pet) {
                      return DropdownMenuItem(
                        value: pet,
                        child: Row(
                          children: [
                            const Icon(Icons.pets, color: green),
                            const SizedBox(width: 12),
                            Text(
                              pet,
                              style: const TextStyle(fontSize: 16),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          selectedPet = value;
                        });
                      }
                    },
                  ),
                ),
              ),

              const SizedBox(height: 26),

              _sectionTitle(
                Icons.shield_outlined,
                'Current Status',
              ),

              const SizedBox(height: 13),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: green.withValues(alpha: 0.18),
                  ),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 25,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.check_circle_outline,
                        color: green,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Normal Mode',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '$selectedPet is currently marked as safe.',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 26),

              _sectionTitle(
                Icons.visibility_outlined,
                'Information Disclosure',
              ),

              const SizedBox(height: 13),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lock_outline, color: green),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Owner Contact: Hidden',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 13),
                    Text(
                      'While Normal Mode is active, public QR scans only display basic pet information.',
                      style: TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                        height: 1.6,
                      ),
                    ),
                    SizedBox(height: 15),
                    Divider(),
                    SizedBox(height: 13),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          color: green,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Email Verification Required',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      'To activate Lost Pet Mode, verify your identity using your registered email address.',
                      style: TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _activateLostPetMode,
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Activate Lost Pet Mode',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    padding: const EdgeInsets.symmetric(
                      vertical: 17,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),
              // DEVELOPMENT PREVIEW ONLY
SizedBox(
  width: double.infinity,
  child: TextButton.icon(
    onPressed: () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => LostPetActiveScreen(
            petName: selectedPet,
          ),
        ),
      );
    },
    icon: const Icon(Icons.visibility_outlined),
    label: const Text('Preview Active State (Demo)'),
    style: TextButton.styleFrom(
      foregroundColor: green,
    ),
  ),
),

const SizedBox(height: 12),

              const Center(
                child: Text(
                  'Your emergency contact will only be shared after successful verification and activation.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 11,
                    height: 1.5,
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
