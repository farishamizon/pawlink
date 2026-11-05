import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:url_launcher/url_launcher.dart';
import 'found_pet_report_screen.dart';

class PublicPetWebScreen extends StatefulWidget {
  final String publicId;

  const PublicPetWebScreen({super.key, required this.publicId});

  @override
  State<PublicPetWebScreen> createState() => _PublicPetWebScreenState();
}

class _PublicPetWebScreenState extends State<PublicPetWebScreen> {
  static const Color pawGreen = Color(0xFF0F9D58);

  Future<Map<String, dynamic>>? _contactFuture;

  @override
  void initState() {
    super.initState();
  }

  Future<Map<String, dynamic>> _getLostPetContact() async {
    final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast1')
        .httpsCallable('getLostPetContact');

    final result = await callable.call({'publicId': widget.publicId});

    return Map<String, dynamic>.from(result.data as Map);
  }

  void _loadContactIfNeeded(bool isLost) {
    if (isLost && _contactFuture == null) {
      _contactFuture = _getLostPetContact();
    } else if (!isLost) {
      _contactFuture = null;
    }
  }

  Future<void> _openContactLink(String scheme, String value) async {
    final uri = Uri(scheme: scheme, path: value);

    try {
      final launched = await launchUrl(uri);

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open the contact application.'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open the contact application.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'PawLink - Pet Information',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1F2937),
        elevation: 1,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('publicPets')
            .doc(widget.publicId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load pet information.',
                textAlign: TextAlign.center,
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (!snapshot.data!.exists) {
            return const Center(child: Text('Pet profile not found.'));
          }

          final pet = snapshot.data!.data() ?? {};

          final String petName = (pet['name'] ?? 'Unknown Pet').toString();

          final String species = (pet['species'] ?? '-').toString();

          final String breed = (pet['breed'] ?? '-').toString();

          final String gender = (pet['gender'] ?? '-').toString();

          final bool isLost = pet['lostPetMode'] == true;

          _loadContactIfNeeded(isLost);

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Card(
                  elevation: 3,
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isLost ? Icons.warning_amber_rounded : Icons.pets,
                          size: 70,
                          color: isLost ? Colors.red : pawGreen,
                        ),

                        const SizedBox(height: 16),

                        if (isLost) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Column(
                              children: [
                                const Text(
                                  '🚨 LOST PET ALERT',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.red,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  '$petName has been reported missing!',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'If you have found this pet, '
                                  'please help reunite it with its owner.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],

                        Text(
                          petName,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 20),

                        _infoRow('Species', species),
                        _infoRow('Breed', breed),
                        _infoRow('Gender', gender),

                        const Divider(height: 32),

                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isLost
                                ? const Color(0xFFFFEBEE)
                                : const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                isLost
                                    ? Icons.warning_rounded
                                    : Icons.check_circle,
                                color: isLost ? Colors.red : pawGreen,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isLost ? 'Status: MISSING' : 'Status: NORMAL',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: isLost ? Colors.red : pawGreen,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        if (isLost) ...[
  _buildContactSection(),

  const SizedBox(height: 22),

  SizedBox(
    width: double.infinity,
    child: ElevatedButton.icon(
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FoundPetReportScreen(
              publicId: widget.publicId,
              petName: petName,
            ),
          ),
        );
      },
      icon: const Icon(Icons.pets),
      label: const Text('I Found This Pet'),
      style: ElevatedButton.styleFrom(
        backgroundColor: pawGreen,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
    ),
  ),
] else
  const Column(
                            children: [
                              Icon(Icons.lock_outline, color: Colors.grey),
                              SizedBox(height: 8),
                              Text(
                                'Owner contact information is private.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildContactSection() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _contactFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          );
        }

        if (snapshot.hasError) {
          return Column(
            children: [
              const Text(
                'Unable to load owner contact information.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  setState(() {
                    _contactFuture = _getLostPetContact();
                  });
                },
                child: const Text('Try Again'),
              ),
            ],
          );
        }

        final contact = snapshot.data ?? {};

        final phone = contact['phoneNumber']?.toString();
        final email = contact['emailAddress']?.toString();

        final hasPhone = phone != null && phone.isNotEmpty;
        final hasEmail = email != null && email.isNotEmpty;

        if (!hasPhone && !hasEmail) {
          return const Column(
            children: [
              Icon(Icons.lock_outline, color: Colors.grey),
              SizedBox(height: 8),
              Text(
                'The owner has not enabled contact sharing.',
                style: TextStyle(fontSize: 13, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
            ],
          );
        }

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9F3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFB7E4C7)),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.contact_phone_outlined,
                color: pawGreen,
                size: 32,
              ),
              const SizedBox(height: 10),
              const Text(
                'Contact Pet Owner',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please contact the owner if you have found this pet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),

              if (hasPhone) ...[
                Text(
                  phone,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _openContactLink('tel', phone),
                    icon: const Icon(Icons.call),
                    label: const Text('Call Owner'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: pawGreen,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (hasEmail) ...[
                Text(
                  email,
                  style: const TextStyle(fontSize: 14),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openContactLink('mailto', email),
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Email Owner'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              '$label:',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B7280),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 15, color: Color(0xFF111827)),
            ),
          ),
        ],
      ),
    );
  }
}
