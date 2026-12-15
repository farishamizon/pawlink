import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:url_launcher/url_launcher.dart';

import '../firebase_environment.dart';
import '../services/found_pet_photo_draft.dart';
import 'found_pet_video_player.dart';
import 'pet_portrait.dart';

class FoundPetReportsScreen extends StatelessWidget {
  const FoundPetReportsScreen({super.key});

  static const Color pawGreen = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.lavender;

  void _showAttachment(
    BuildContext context,
    String reportId,
    String attachmentId, {
    bool video = false,
  }) {
    if (!foundPetMediaAvailable) return;
    final auth = FirebaseAuth.instance;
    final ownerId = auth.currentUser?.uid;
    if (ownerId == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => _ReportAttachmentDialog(
        auth: auth,
        ownerId: ownerId,
        video: video,
        load: () => FoundPetPhotoDraft.read(
          FirebaseFunctions.instanceFor(region: 'asia-southeast1'),
          reportId,
          attachmentId,
          video: video,
        ),
      ),
    );
  }

  // ==========================================
  // 1. MARK REPORT AS REVIEWED
  // ==========================================

  Future<void> _markAsReviewed(BuildContext context, String reportId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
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
      builder: (_) =>
          const Center(child: CircularProgressIndicator(color: pawGreen)),
    );

    try {
      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );

      final callable = functions.httpsCallable('markFoundPetReportReviewed');

      final result = await callable.call<Map<String, dynamic>>({
        'reportId': reportId,
      });

      if (!context.mounted) return;

      // Close loading dialog.
      Navigator.of(context, rootNavigator: true).pop();

      if (result.data['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Report marked as reviewed successfully!'),
            backgroundColor: pawGreen,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to update report.')),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Unable to update report.')),
      );
    } catch (_) {
      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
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
    if (useFirebaseEmulators) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Google Maps is unavailable in Local Testing mode.'),
        ),
      );
      return;
    }
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$latitude,$longitude',
    });

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to open Google Maps.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to open Google Maps.')),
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
          Icon(icon, size: 20, color: pawGreen),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PawLinkStyle.secondaryText,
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
    final photos = (data['attachments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where(
          (attachment) =>
              attachment['kind'] == 'photo' && attachment['id'] is String,
        )
        .take(3)
        .toList();

    // ------------------------------------------
    // PET NAME
    // ------------------------------------------

    final petId = data['petId'] as String?;

    Widget buildPetHeader(Map<String, dynamic>? petData) {
      final petName = petData?['name'] as String?;
      final photoUrl = petData?['photoUrl'] as String? ?? '';

      return Row(
        children: [
          PetPortrait(
            photoUrl: photoUrl,
            size: 44,
            background: lightGreen,
            iconColor: pawGreen,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              petName == null || petName.isEmpty
                  ? 'Found Pet Report'
                  : '$petName — Found Pet Report',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      );
    }

    final petHeaderWidget = petId == null || petId.isEmpty
        ? buildPetHeader(null)
        : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('pets')
                .doc(petId)
                .snapshots(),
            builder: (context, snapshot) {
              return buildPetHeader(snapshot.data?.data());
            },
          );

    // ------------------------------------------
    // REPORT INFORMATION
    // ------------------------------------------

    final finderName = (data['finderName'] as String?)?.trim() ?? '';

    final finderPhone = (data['finderPhone'] as String?)?.trim() ?? '';

    final location = (data['locationDescription'] as String?)?.trim() ?? '';

    final message = (data['message'] as String?)?.trim() ?? '';

    final status = (data['status'] as String?) ?? 'pending';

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
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: PawLinkStyle.outline),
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
              Expanded(child: petHeaderWidget),
              const SizedBox(width: 8),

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
                  borderRadius: PawLinkStyle.cardRadius,
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: isReviewed
                        ? PawLinkStyle.success
                        : PawLinkStyle.caution,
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
              color: PawLinkStyle.secondaryText,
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
                icon: const Icon(Icons.map_outlined),
                label: const Text('View on Google Maps'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: pawGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],

          // ------------------------------------
          // MARK AS REVIEWED BUTTON
          // ------------------------------------
          if (foundPetMediaAvailable && photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Report photos',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (var index = 0; index < photos.length; index++)
                  OutlinedButton.icon(
                    onPressed: () => _showAttachment(
                      context,
                      document.id,
                      photos[index]['id'] as String,
                    ),
                    icon: const Icon(Icons.photo_outlined),
                    label: Text('View photo ${index + 1}'),
                  ),
              ],
            ),
          ],
          if (foundPetMediaAvailable &&
              (kIsWeb || defaultTargetPlatform == TargetPlatform.android) &&
              (data['attachments'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .any(
                    (attachment) =>
                        attachment['id'] == 'slot3' &&
                        attachment['kind'] == 'video',
                  )) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () =>
                  _showAttachment(context, document.id, 'slot3', video: true),
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Play report video'),
            ),
          ],

          if (!isReviewed) ...[
            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _markAsReviewed(context, document.id),
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Mark as Reviewed'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: pawGreen,
                  side: const BorderSide(color: pawGreen),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],

          // REVIEWED CONFIRMATION
          if (isReviewed) ...[
            const SizedBox(height: 10),

            const Row(
              children: [
                Icon(Icons.check_circle, color: pawGreen, size: 18),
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
        body: Center(child: Text('Please sign in to view reports.')),
      );
    }

    // Query only reports belonging to this owner.
    final reportsStream = FirebaseFirestore.instance
        .collection('foundPetReports')
        .where('ownerId', isEqualTo: user.uid)
        .snapshots();

    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,

      appBar: AppBar(
        title: const Text('Found Pet Reports'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
      ),

      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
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
              child: CircularProgressIndicator(color: pawGreen),
            );
          }

          final reports = snapshot.data!.docs.toList();

          // Sort reports by submission date.
          // Sorting locally avoids requiring
          // a Firestore composite index.
          reports.sort((a, b) {
            final aDate = a.data()['createdAt'];
            final bDate = b.data()['createdAt'];

            final aTime = aDate is Timestamp ? aDate.millisecondsSinceEpoch : 0;

            final bTime = bDate is Timestamp ? bDate.millisecondsSinceEpoch : 0;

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
                      style: TextStyle(color: PawLinkStyle.secondaryText),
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
              return _reportCard(context, reports[index]);
            },
          );
        },
      ),
    );
  }
}

class _ReportAttachmentDialog extends StatefulWidget {
  const _ReportAttachmentDialog({
    required this.auth,
    required this.ownerId,
    required this.video,
    required this.load,
  });

  final FirebaseAuth auth;
  final String ownerId;
  final bool video;
  final Future<Uint8List> Function() load;

  @override
  State<_ReportAttachmentDialog> createState() =>
      _ReportAttachmentDialogState();
}

class _ReportAttachmentDialogState extends State<_ReportAttachmentDialog> {
  late final StreamSubscription<User?> _authSubscription;
  Uint8List? _bytes;
  MemoryImage? _photo;
  bool _revoked = false;
  bool _failed = false;

  bool get _sameAccount => widget.auth.currentUser?.uid == widget.ownerId;

  @override
  void initState() {
    super.initState();
    _authSubscription = widget.auth.authStateChanges().listen((user) {
      if (user?.uid == widget.ownerId || _revoked || !mounted) return;
      _evictPhoto();
      setState(() {
        _revoked = true;
        _bytes = null;
      });
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      if (!_sameAccount) throw StateError('Account changed');
      final bytes = await widget.load();
      if (!mounted || _revoked) return;
      if (!_sameAccount) throw StateError('Account changed');
      setState(() {
        if (widget.video) {
          _bytes = bytes;
        } else {
          _photo = MemoryImage(bytes);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _evictPhoto() {
    final photo = _photo;
    _photo = null;
    if (photo != null) unawaited(photo.evict());
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    _evictPhoto();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final photo = _photo;
    final label = widget.video ? 'video' : 'photo';
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      title: Text('Report $label'),
      content: SizedBox(
        width: 520,
        child: switch ((_revoked || !_sameAccount, _failed, bytes, photo)) {
          (true, _, _, _) => const Text(
            'Sign in again to view this attachment.',
          ),
          (_, true, _, _) => Text(
            'This $label is unavailable. Close and try again.',
          ),
          (_, _, final Uint8List video, _) => FoundPetVideoPlayer(
            bytes: video,
            mime: 'video/mp4',
          ),
          (_, _, _, final MemoryImage image) => ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .55,
            ),
            child: InteractiveViewer(
              child: Image(
                image: image,
                semanticLabel: 'Report photo attachment',
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('This photo could not be displayed.'),
              ),
            ),
          ),
          _ => LinearProgressIndicator(semanticsLabel: 'Loading report $label'),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
