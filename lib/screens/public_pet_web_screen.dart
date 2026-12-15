import 'dart:async';

import '../theme/pawlink_style.dart';
import 'pet_portrait.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:url_launcher/url_launcher.dart';

import '../firebase_environment.dart';
import 'found_pet_report_screen.dart';
import 'public_pet_network_stub.dart'
    if (dart.library.js_interop) 'public_pet_network_web.dart';

typedef PublicPetSnapshot = ({bool fromCache, Map<String, dynamic>? pet});

enum _Status { checking, unknown, notFound, normal, lost }

class PublicPetWebScreen extends StatefulWidget {
  final String publicId;

  const PublicPetWebScreen({
    super.key,
    required this.publicId,
    this.watchStatus,
    this.fetchStatus,
    this.fetchContact,
    this.networkChanges,
    this.launchContact,
  });

  final Stream<PublicPetSnapshot> Function()? watchStatus;
  final Future<PublicPetSnapshot> Function()? fetchStatus;
  final Future<Map<String, dynamic>> Function()? fetchContact;
  final Stream<bool>? networkChanges;
  final Future<bool> Function(Uri)? launchContact;

  @override
  State<PublicPetWebScreen> createState() => _PublicPetWebScreenState();
}

class _PublicPetWebScreenState extends State<PublicPetWebScreen> {
  static const Color pawGreen = PawLinkStyle.midnight;

  static const _verificationTimeout = Duration(seconds: 8);
  static const _contactLifetime = Duration(seconds: 30);

  StreamSubscription<PublicPetSnapshot>? _statusSubscription;
  StreamSubscription<bool>? _networkSubscription;
  Timer? _statusTimer;
  Timer? _contactTimer;
  _Status _status = _Status.checking;
  Map<String, dynamic>? _pet;
  Map<String, dynamic>? _contact;
  bool _checkingContact = false;
  bool _offline = false;
  int _watchVersion = 0;
  int _contactVersion = 0;

  DocumentReference<Map<String, dynamic>> get _profile =>
      FirebaseFirestore.instance.collection('publicPets').doc(widget.publicId);

  PublicPetSnapshot _snapshot(DocumentSnapshot<Map<String, dynamic>> result) =>
      (fromCache: result.metadata.isFromCache, pet: result.data());

  @override
  void initState() {
    super.initState();
    _networkSubscription = (widget.networkChanges ?? publicPetNetworkChanges)
        .listen((online) {
          _offline = !online;
          if (online) {
            unawaited(_retryStatus());
          } else {
            _stopWatching();
            _applyStatus(_Status.unknown);
          }
        });
    _watchStatus();
  }

  @override
  void didUpdateWidget(covariant PublicPetWebScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.publicId != widget.publicId) unawaited(_retryStatus());
  }

  void _stopWatching() {
    _watchVersion++;
    _statusTimer?.cancel();
    unawaited(_statusSubscription?.cancel());
    _statusSubscription = null;
  }

  void _watchStatus() {
    if (_offline) return;
    final version = _watchVersion;
    if (_status == _Status.checking) {
      _statusTimer = Timer(_verificationTimeout, () {
        if (mounted && version == _watchVersion) _applyStatus(_Status.unknown);
      });
    }
    _statusSubscription =
        (widget.watchStatus?.call() ??
                _profile.snapshots(includeMetadataChanges: true).map(_snapshot))
            .listen(
              (result) {
                if (mounted && version == _watchVersion) _applySnapshot(result);
              },
              onError: (Object error) {
                if (mounted && version == _watchVersion) {
                  _applyStatus(_Status.unknown);
                }
              },
              onDone: () {
                if (mounted && version == _watchVersion) {
                  _applyStatus(_Status.unknown);
                }
              },
            );
  }

  Future<void> _retryStatus() async {
    _stopWatching();
    _applyStatus(_Status.checking);
    final version = _watchVersion;
    try {
      final result =
          await (widget.fetchStatus?.call() ??
                  _profile
                      .get(const GetOptions(source: Source.server))
                      .then(_snapshot))
              .timeout(_verificationTimeout);
      if (mounted && version == _watchVersion) {
        if (!result.fromCache) _offline = false;
        _applySnapshot(result);
      }
    } catch (_) {
      if (mounted && version == _watchVersion) _applyStatus(_Status.unknown);
    }
    if (mounted && version == _watchVersion) _watchStatus();
  }

  void _applySnapshot(PublicPetSnapshot result) {
    final pet = result.pet;
    final lost = pet?['lostPetMode'];
    if (result.fromCache) {
      _applyStatus(_Status.unknown);
    } else if (pet == null) {
      _applyStatus(_Status.notFound);
    } else if (lost is bool) {
      _applyStatus(lost ? _Status.lost : _Status.normal, pet);
    } else {
      _applyStatus(_Status.unknown);
    }
  }

  void _applyStatus(_Status status, [Map<String, dynamic>? pet]) {
    _statusTimer?.cancel();
    final becameLost = status == _Status.lost && _status != _Status.lost;
    setState(() {
      _status = status;
      _pet = pet;
      if (status != _Status.lost || becameLost) _clearContact();
    });
    if (becameLost) unawaited(_verifyContact());
  }

  void _clearContact() {
    _contactVersion++;
    _contactTimer?.cancel();
    _contact = null;
    _checkingContact = false;
  }

  Future<Map<String, dynamic>> _getLostPetContact() async {
    final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast1')
        .httpsCallable('getLostPetContact');
    final result = await callable.call({'publicId': widget.publicId});
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> _verifyContact({String? scheme}) async {
    if (_status != _Status.lost || _checkingContact) return;
    setState(() {
      _clearContact();
      _checkingContact = true;
    });
    final version = _contactVersion;
    Map<String, dynamic> contact;
    try {
      contact = await (widget.fetchContact?.call() ?? _getLostPetContact())
          .timeout(_verificationTimeout);
    } catch (_) {
      if (mounted && version == _contactVersion) _applyStatus(_Status.unknown);
      return;
    }
    if (!mounted || version != _contactVersion || _status != _Status.lost) {
      return;
    }
    setState(() {
      _checkingContact = false;
      _contact = contact;
    });
    _contactTimer = Timer(_contactLifetime, () {
      if (mounted && version == _contactVersion) setState(_clearContact);
    });
    if (scheme != null) {
      final value = _contactValue(contact, scheme);
      if (value != null) await _openContactLink(scheme, value);
    }
  }

  String? _contactValue(Map<String, dynamic>? contact, String scheme) {
    if (contact?['available'] != true) return null;
    final value = contact![scheme == 'tel' ? 'phoneNumber' : 'emailAddress'];
    return value is String && value.isNotEmpty ? value : null;
  }

  Future<void> _openContactLink(String scheme, String value) async {
    if (useFirebaseEmulators) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'External contact is unavailable in Local Testing mode.',
          ),
        ),
      );
      return;
    }
    final uri = Uri(scheme: scheme, path: value);
    try {
      final launched = await (widget.launchContact ?? launchUrl)(uri);
      if (launched || !mounted) return;
    } catch (_) {
      if (!mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Unable to open the contact application.')),
    );
  }

  @override
  void dispose() {
    _stopWatching();
    unawaited(_networkSubscription?.cancel());
    _clearContact();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        title: const Text(
          'PawLink - Pet Information',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: PawLinkStyle.primaryText,
        elevation: 1,
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_status == _Status.checking) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_status == _Status.unknown) {
      return PawLinkScrollBody(
        maxWidth: 480,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(PawLinkStyle.inset),
            child: Column(
              children: [
                const Icon(
                  Icons.wifi_off,
                  color: PawLinkStyle.midnight,
                  size: 36,
                ),
                const SizedBox(height: PawLinkStyle.gap),
                const Text(
                  "Status unknown — unable to verify the pet's current status.",
                  style: PawLinkStyle.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: PawLinkStyle.gap),
                const Text(
                  'Owner contact information is withheld until the status can be verified. '
                  'Keep or photograph the QR tag and scan it again when you have internet access.',
                  style: PawLinkStyle.appDetail,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: PawLinkStyle.gap),
                FilledButton(
                  onPressed: _retryStatus,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_status == _Status.notFound) {
      return const PawLinkScrollBody(
        maxWidth: 480,
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(PawLinkStyle.inset),
            child: Column(
              children: [
                Icon(
                  Icons.qr_code_rounded,
                  color: PawLinkStyle.midnight,
                  size: 36,
                ),
                SizedBox(height: PawLinkStyle.gap),
                Text('QR tag unavailable', style: PawLinkStyle.title),
                SizedBox(height: PawLinkStyle.gap),
                Text('Pet profile not found.', textAlign: TextAlign.center),
                Text(
                  'Check that the code was scanned correctly. If you have another tag for this pet, scan that tag.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final pet = _pet!;

    final String petName = (pet['name'] ?? 'Unknown Pet').toString();
    final photoUrl = (pet['photoUrl'] ?? '').toString();

    final String species = (pet['species'] ?? '-').toString();

    final String breed = (pet['breed'] ?? '-').toString();

    final String gender = (pet['gender'] ?? '-').toString();

    final isLost = _status == _Status.lost;

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: PawLinkStyle.cardRadius,
              side: const BorderSide(color: PawLinkStyle.outline),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PetPortrait(photoUrl: photoUrl, size: 88, iconSize: 42),

                  const SizedBox(height: 16),

                  if (isLost) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: PawLinkStyle.coral,
                        borderRadius: PawLinkStyle.cardRadius,
                        border: Border.all(
                          color: PawLinkStyle.warning.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            '🚨 LOST PET ALERT',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: PawLinkStyle.warning,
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
                    style: PawLinkStyle.appHeadline,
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
                          ? PawLinkStyle.coral
                          : PawLinkStyle.successSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isLost ? Icons.warning_rounded : Icons.check_circle,
                          color: isLost ? PawLinkStyle.warning : PawLinkStyle.success,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            isLost ? 'Status: MISSING' : 'Status: NORMAL',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: isLost ? PawLinkStyle.warning : PawLinkStyle.success,
                            ),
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
                                petPhotoUrl: photoUrl,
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
                        Icon(Icons.lock_outline, color: PawLinkStyle.secondaryText),
                        SizedBox(height: 8),
                        Text(
                          'Owner contact information is private.',
                          style: TextStyle(fontSize: 13, color: PawLinkStyle.secondaryText),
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
  }

  Widget _buildContactSection() {
    if (_checkingContact) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: CircularProgressIndicator(),
      );
    }
    if (_contact == null) {
      return TextButton(
        onPressed: _verifyContact,
        child: const Text('Verify owner contact'),
      );
    }
    final phone = _contactValue(_contact, 'tel');
    final email = _contactValue(_contact, 'mailto');

    final hasPhone = phone != null && phone.isNotEmpty;
    final hasEmail = email != null && email.isNotEmpty;

    if (!hasPhone && !hasEmail) {
      return const Column(
        children: [
          Icon(Icons.lock_outline, color: PawLinkStyle.secondaryText),
          SizedBox(height: 8),
          Text(
            'The owner has not enabled contact sharing.',
            style: TextStyle(fontSize: 13, color: PawLinkStyle.secondaryText),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PawLinkStyle.mist,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: PawLinkStyle.outline),
      ),
      child: Column(
        children: [
          const Icon(Icons.contact_phone_outlined, color: pawGreen, size: 32),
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
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _verifyContact(scheme: 'tel'),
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
                onPressed: () => _verifyContact(scheme: 'mailto'),
                icon: const Icon(Icons.email_outlined),
                label: const Text('Email Owner'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              '$label:',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B7280),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: const TextStyle(fontSize: 15, color: PawLinkStyle.primaryText),
            ),
          ),
        ],
      ),
    );
  }
}
