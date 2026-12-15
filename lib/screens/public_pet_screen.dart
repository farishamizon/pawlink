import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';

class PublicPetScreen extends StatelessWidget {
  final String petName;
  final String petId;
  final String species;
  final String breed;

  const PublicPetScreen({
    super.key,
    this.petName = 'Milo',
    this.petId = 'pet001',
    this.species = 'Dog',
    this.breed = 'Golden Retriever',
  });

  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.mist;

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: PawLinkStyle.secondaryText,
                fontSize: 13,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        centerTitle: true,
        title: const Text(
          'Pet Information',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      body: SafeArea(
        child: PawLinkScrollBody(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: PawLinkStyle.cardRadius,
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 42,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.pets,
                        color: green,
                        size: 43,
                      ),
                    ),
                    const SizedBox(height: 13),
                    Text(
                      petName,
                      style: PawLinkStyle.appHeadline,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      breed,
                      style: const TextStyle(
                        color: PawLinkStyle.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Chip(
                      label: Text('Normal Mode'),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: green),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(19),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: PawLinkStyle.cardRadius,
                  border: Border.all(
                    color: PawLinkStyle.outline,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.info_outline, color: green),
                        SizedBox(width: 9),
                        Text(
                          'Basic Pet Information',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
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

              const SizedBox(height: 22),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: PawLinkStyle.cardRadius,
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline, color: green),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Owner Privacy Protected',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Owner contact information is hidden while Lost Pet Mode is inactive.',
                            style: TextStyle(
                              fontSize: 12,
                              color: PawLinkStyle.secondaryText,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              const Text(
                'Powered by PawLink',
                style: TextStyle(
                  color: PawLinkStyle.secondaryText,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
