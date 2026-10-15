
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class MedicalNoteDetailsScreen extends StatelessWidget {
  final String petId;
  final String noteId;

  const MedicalNoteDetailsScreen({
    super.key,
    required this.petId,
    required this.noteId,
  });

  static const green = Color(0xFF0F9D58);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        title: const Text(
          'Diary Details',
          style: TextStyle(
            color: Color(0xFF222222),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('pets')
            .doc(petId)
            .collection('medicalNotes')
            .doc(noteId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load diary entry.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: green),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(
              child: Text('Diary entry not found.'),
            );
          }

          final data = snapshot.data!.data()!;
          final title = (data['title'] ?? '').toString();
          final notes = (data['notes'] ?? '').toString();

          final timestamp = data['entryDate'] as Timestamp?;
          final date = timestamp?.toDate();

          final dateText = date == null
              ? 'No date'
              : '${date.day}/${date.month}/${date.year}';

          final timeText = date == null
              ? ''
              : TimeOfDay.fromDateTime(date).format(context);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      color: green,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text('$dateText • $timeText'),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  'Observation Notes',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.grey.shade200,
                    ),
                  ),
                  child: Text(
                    notes,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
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
