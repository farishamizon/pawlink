import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:url_launcher/url_launcher.dart';

class FoundPetReportsScreen extends StatelessWidget {
  const FoundPetReportsScreen({super.key});

  static const Color pawGreen = Color(0xFF119447);
  static const Color lightGreen = Color(0xFFF0F9F3);

  // ==========================================
  // 1. MARK REPORT AS REVIEWED
  // ==========================================

  Future<void> _markAsReviewed(
    BuildContext context,
    String reportId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Mark Report as Reviewed?'),
        content: const Text(
          'This report will be marked as reviewed.\n\n'
          'Lost Pet Mode will remain active until you '
          'manually mark your pet as found.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // Display loading dialog.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(
          color: pawGreen,
        ),
      ),
    );

    try {
      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );

      final callable = functions.httpsCallable(
        'markFoundPetReportReviewed',
      );

      final result = await callable.call<Map<String, dynamic>>({
        'reportId': reportId,
      });

      if (!context.mounted) return;

      // Close loading dialog.
      Navigator.of(context, rootNavigator: true).pop();

      if (result.data['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Report marked as reviewed successfully!',
            ),
            backgroundColor: pawGreen,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to update report.'),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Unable to update report.',
          ),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Something went wrong. Please try again.',
          ),
        ),
      );
    }
  }

  // ==========================================
  // 2. OPEN GOOGLE MAPS
  // ==========================================

  Future<void> _openGoogleMaps(
    BuildContext context,
    double latitude,
    double longitude,
  ) async {
    final url = Uri.https(
      'www.google.com',
      '/maps/search/',
      {
        'api': '1',
        'query': '$latitude,$longitude',
      },
    );

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open Google Maps.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open Google Maps.'),
          ),
        );
      }
    }
  }

  // ==========================================
  // 3. FORMAT DATE
  // ==========================================

  String _formatDate(dynamic value) {
    if (value is! Timestamp) {
      return 'Date unavailable';
    }

    final date = value.toDate().toLocal();

    String twoDigits(int number) {
      return number.toString().padLeft(2, '0');
    }

    return '${twoDigits(date.day)}/'
        '${twoDigits(date.month)}/'
        '${date.year}  '
        '${twoDigits(date.hour)}:'
        '${twoDigits(date.minute)}';
  }

  // ==========================================
  // 4. REPORT DETAIL ROW
  // ==========================================

  Widget _detailRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: pawGreen,
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  value.isEmpty ? 'Not provided' : value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 5. FOUND PET REPORT CARD
  // ==========================================

  Widget _reportCard(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();

    // ------------------------------------------
    // PET NAME
    // ------------------------------------------

    final petId = data['petId'] as String?;

    final petNameWidget = petId == null || petId.isEmpty
        ? const Text(
            'Found Pet Report',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          )
        : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('pets')
                .doc(petId)
                .snapshots(),
            builder: (context, snapshot) {
              if (!snapshot.hasData || !snapshot.data!.exists) {
                return const Text(
                  'Found Pet Report',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                );
              }

              final petData = snapshot.data!.data();

              final petName =
                  petData?['name'] as String? ?? 'Pet';

              return Text(
                '$petName — Found Pet Report',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              );
            },
          );

    // ------------------------------------------
    // REPORT INFORMATION
    // ------------------------------------------

    final finderName =
        (data['finderName'] as String?)?.trim() ?? '';

    final finderPhone =
        (data['finderPhone'] as String?)?.trim() ?? '';

    final location =
        (data['locationDescription'] as String?)?.trim() ?? '';

    final message =
        (data['message'] as String?)?.trim() ?? '';

    final status =
        (data['status'] as String?) ?? 'pending';

    final isReviewed = status == 'reviewed';

    final latitude = data['latitude'];
    final longitude = data['longitude'];

    final hasGPS = latitude is num && longitude is num;

    // ------------------------------------------
    // REPORT CARD UI
    // ------------------------------------------

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFE2EBE5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ------------------------------------
          // HEADER
          // ------------------------------------

          Row(
            children: [
              const CircleAvatar(
                backgroundColor: lightGreen,
                child: Icon(
                  Icons.pets,
                  color: pawGreen,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: petNameWidget,
              ),

              // STATUS BADGE
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isReviewed
                      ? const Color(0xFFE6F6EB)
                      : const Color(0xFFFFF4E5),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: isReviewed
                        ? pawGreen
                        : const Color(0xFFB76A00),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // SUBMISSION DATE
          Text(
            'Submitted: ${_formatDate(data['createdAt'])}',
            style: const TextStyle(
              fontSize: 12,
              color: Colors.black54,
            ),
          ),

          const Divider(height: 30),

          // FINDER NAME
          _detailRow(
            icon: Icons.person_outline,
            label: 'Finder Name',
            value: finderName,
          ),

          // CONTACT NUMBER
          _detailRow(
            icon: Icons.phone_outlined,
            label: 'Contact Number',
            value: finderPhone,
          ),

          // LOCATION
          _detailRow(
            icon: Icons.location_on_outlined,
            label: 'Location Found',
            value: location.isEmpty && hasGPS
                ? 'GPS location provided'
                : location,
          ),

          // MESSAGE
          _detailRow(
            icon: Icons.message_outlined,
            label: 'Additional Message',
            value: message,
          ),

          // ------------------------------------
          // GOOGLE MAPS BUTTON
          // ------------------------------------

          if (hasGPS) ...[
            const SizedBox(height: 5),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _openGoogleMaps(
                  context,
                  latitude.toDouble(),
                  longitude.toDouble(),
                ),
                icon: const Icon(
                  Icons.map_outlined,
                ),
                label: const Text(
                  'View on Google Maps',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: pawGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ],

          // ------------------------------------
          // MARK AS REVIEWED BUTTON
          // ------------------------------------

          if (!isReviewed) ...[
            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _markAsReviewed(
                  context,
                  document.id,
                ),
                icon: const Icon(
                  Icons.check_circle_outline,
                ),
                label: const Text(
                  'Mark as Reviewed',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: pawGreen,
                  side: const BorderSide(
                    color: pawGreen,
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ],

          // REVIEWED CONFIRMATION
          if (isReviewed) ...[
            const SizedBox(height: 10),

            const Row(
              children: [
                Icon(
                  Icons.check_circle,
                  color: pawGreen,
                  size: 18,
                ),
                SizedBox(width: 8),
                Text(
                  'Report reviewed',
                  style: TextStyle(
                    color: pawGreen,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // 6. OWNER REPORTS SCREEN
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: Text(
            'Please sign in to view reports.',
          ),
        ),
      );
    }

    // Query only reports belonging to this owner.
    final reportsStream = FirebaseFirestore.instance
        .collection('foundPetReports')
        .where(
          'ownerId',
          isEqualTo: user.uid,
        )
        .snapshots();

    return Scaffold(
      backgroundColor: const Color(0xFFFAFBFA),

      appBar: AppBar(
        title: const Text(
          'Found Pet Reports',
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
      ),

      body: StreamBuilder<
          QuerySnapshot<Map<String, dynamic>>>(
        stream: reportsStream,
        builder: (context, snapshot) {
          // ERROR
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Unable to load reports. '
                  'Please check your connection and permissions.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          // LOADING
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(
                color: pawGreen,
              ),
            );
          }

          final reports = snapshot.data!.docs.toList();

          // Sort reports by submission date.
          // Sorting locally avoids requiring
          // a Firestore composite index.
          reports.sort((a, b) {
            final aDate = a.data()['createdAt'];
            final bDate = b.data()['createdAt'];

            final aTime = aDate is Timestamp
                ? aDate.millisecondsSinceEpoch
                : 0;

            final bTime = bDate is Timestamp
                ? bDate.millisecondsSinceEpoch
                : 0;

            return bTime.compareTo(aTime);
          });

          // EMPTY STATE
          if (reports.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.mark_email_read_outlined,
                      size: 65,
                      color: pawGreen,
                    ),

                    SizedBox(height: 16),

                    Text(
                      'No Found Pet Reports Yet',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    SizedBox(height: 8),

                    Text(
                      'Reports submitted by people who '
                      'find your missing pets will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          // REPORT LIST
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: reports.length,
            itemBuilder: (context, index) {
              return _reportCard(
                context,
                reports[index],
              );
            },
          );
        },
      ),
    );
  }
}