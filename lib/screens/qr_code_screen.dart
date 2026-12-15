import '../theme/pawlink_style.dart';
import 'pet_portrait.dart';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'public_pet_screen.dart';
import 'qr_tag_verification_screen.dart';
import '../firebase_environment.dart';
import '../services/qr_png_export.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

class QRCodeScreen extends StatefulWidget {
  final String petName;
  final String petId;
  final Stream<Map<String, dynamic>?> Function(String petId)? watchPet;
  final Future<bool> Function(String petId)? requestQrIdentity;
  final Future<void> Function(String petId, String publicId)?
  reconcilePublicProfile;

  const QRCodeScreen({
    super.key,
    this.petName = 'Milo',
    this.petId = 'pet001',
    this.watchPet,
    this.requestQrIdentity,
    this.reconcilePublicProfile,
  });

  @override
  State<QRCodeScreen> createState() => _QRCodeScreenState();
}

class _QRCodeScreenState extends State<QRCodeScreen> {
  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.mist;

  static final _publicIdPattern = RegExp(r'^[A-Za-z0-9]{20,128}$');

  late Stream<Map<String, dynamic>?> _petStream;
  bool _isGenerating = false;
  bool _awaitingPublicId = false;
  bool _isExporting = false;
  bool _changingTag = false;
  int _minimumTagVersion = 0;
  String? _generationError;
  String? _reconciledPublicId;

  Stream<Map<String, dynamic>?> _watchPet() {
    return widget.watchPet?.call(widget.petId) ??
        FirebaseFirestore.instance
            .collection('pets')
            .doc(widget.petId)
            .snapshots()
            .map((snapshot) => snapshot.data());
  }

  Future<bool> _requestQrIdentity(String petId) async {
    final result =
        await FirebaseFunctions.instanceFor(region: 'asia-southeast1')
            .httpsCallable('ensurePetQRIdentity')
            .call<Map<String, dynamic>>({'petId': petId});
    return result.data['success'] == true;
  }

  Future<void> _reconcilePublicProfile(String petId, String publicId) async {
    try {
      final reconcile = widget.reconcilePublicProfile;

      if (reconcile != null) {
        await reconcile(petId, publicId);
        return;
      }
      await FirebaseFunctions.instanceFor(region: 'asia-southeast1')
          .httpsCallable('ensurePetQRIdentity')
          .call<Map<String, dynamic>>({'petId': petId, 'reconcileOnly': true});
    } catch (_) {
      if (!mounted || widget.petId != petId) return;
      if (_reconciledPublicId != publicId) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to refresh public pet information. '
            'Please reopen this screen to retry.',
          ),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _petStream = _watchPet();
  }

  @override
  void didUpdateWidget(covariant QRCodeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.petId != oldWidget.petId ||
        widget.watchPet != oldWidget.watchPet) {
      _petStream = _watchPet();
      _isGenerating = false;
      _awaitingPublicId = false;
      _minimumTagVersion = 0;
      _generationError = null;
      _reconciledPublicId = null;
    }
  }

  String? _validPublicId(Object? value) {
    return value is String && _publicIdPattern.hasMatch(value) ? value : null;
  }

  Future<void> _changeTag(QrTagAction action, int version, bool missing) async {
    if (_changingTag || _isExporting) return;
    final petId = widget.petId;
    setState(() => _changingTag = true);
    try {
      final change = switch (action) {
        QrTagAction.replace => 'The old printed tag will stop working. Print and attach the replacement tag.',
        QrTagAction.recover => 'A new code will replace the invalid tag. Your pet and its records will be kept. Print and attach the new code.',
        QrTagAction.revoke => 'This tag will stop opening the public pet page. Your pet and existing reports will be kept.',
        QrTagAction.issue =>
          'A new tag will be issued. Print it and attach it to your pet.',
      };
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(action.label),
          content: Text(
            missing
                ? '$change\n\nYour pet is missing. Finders who scan the old physical tag will be unable to use it once it is revoked or replaced. Information previously copied by finders may still exist.'
                : '$change\n\nInformation previously copied by finders may still exist.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Send verification code'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || widget.petId != petId) return;
      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );
      final data = <String, Object>{
        'petId': petId,
        'version': version,
        'action': action.name,
        'confirmedMissing': missing,
      };
      final request = await functions
          .httpsCallable('requestQrTagOTP')
          .call<Map<String, dynamic>>(data);
      final requestId = request.data['requestId'] as String;
      if (!mounted || widget.petId != petId) return;
      final updated = await Navigator.push<int>(
        context,
        MaterialPageRoute(
          builder: (_) => QrTagVerificationScreen(
            action: action,
            verify: (code) async {
              final response = await functions
                  .httpsCallable('applyQrTagAction')
                  .call<Map<String, dynamic>>({
                    ...data,
                    'requestId': requestId,
                    'code': code,
                  });
              return response.data['version'] as int;
            },
          ),
        ),
      );
      if (updated == null || !mounted || widget.petId != petId) return;
      setState(() => _minimumTagVersion = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == QrTagAction.revoke ? 'QR tag revoked.' : 'New QR tag ready. Download, print and attach it to your pet.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Unable to request verification.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to start the QR tag change. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _changingTag = false);
    }
  }

  Future<void> _generateQrCode() async {
    if (_isGenerating || _awaitingPublicId) return;

    final petStream = _petStream;
    final petId = widget.petId;
    setState(() {
      _isGenerating = true;
      _generationError = null;
    });

    String? errorMessage = 'Unable to generate the QR code. Please try again.';
    try {
      final request = widget.requestQrIdentity ?? _requestQrIdentity;
      if (await request(petId)) {
        errorMessage = null;
      }
    } on FirebaseFunctionsException catch (error) {
      errorMessage = error.message ?? errorMessage;
    } catch (_) {
      // Use the generic message for unexpected failures.
    }

    if (!mounted || _petStream != petStream) return;
    setState(() {
      _isGenerating = false;
      _awaitingPublicId = errorMessage == null;
      _generationError = errorMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: green),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Pet QR Code',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: PawLinkStyle.primaryText,
          ),
        ),
      ),
      body: StreamBuilder<Map<String, dynamic>?>(
        key: ValueKey(widget.petId),
        stream: _petStream,
        builder: _buildBody,
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AsyncSnapshot<Map<String, dynamic>?> snapshot,
  ) {
    final pet = snapshot.hasError ? null : snapshot.data;
    final version = pet?['qrTagVersion'] is int
        ? pet!['qrTagVersion'] as int
        : 0;
    final updating = version < _minimumTagVersion;
    final publicId = updating ? null : _validPublicId(pet?['publicId']);
    final storedId = pet?['publicId'];
    final recoverable =
        !updating &&
        publicId == null &&
        storedId is String &&
        RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(storedId);
    final revoked =
        !updating && pet != null && !pet.containsKey('publicId') && version > 0;
    final canUseQr = publicId != null && !_isGenerating && !_changingTag;
    final canExportQr = canUseQr && !_isExporting;
    if (publicId != null &&
        canUseQr &&
        pet?['deletionStatus'] != 'deleting' &&
        _reconciledPublicId != publicId &&
        (widget.reconcilePublicProfile != null ||
            (widget.watchPet == null && widget.requestQrIdentity == null))) {
      final petId = widget.petId;
      final activeId = publicId;

      _reconciledPublicId = activeId;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            widget.petId != petId ||
            _reconciledPublicId != activeId ||
            _changingTag) {
          return;
        }

        _reconcilePublicProfile(petId, activeId);
      });
    }

    return SafeArea(
      child: PawLinkScrollBody(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: lightGreen,
                borderRadius: PawLinkStyle.cardRadius,
              ),
              child: const Column(
                children: [
                  Icon(Icons.pets, color: green, size: 35),
                  SizedBox(height: 10),
                  Text(
                    'Your Pet\'s Digital Identity',
                    textAlign: TextAlign.center,
                    style: PawLinkStyle.title,
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Keep your pet connected and identifiable with a unique QR code.',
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

            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: PawLinkStyle.cardRadius,
                border: Border.all(color: PawLinkStyle.outline),
              ),
              child: Column(
                children: [
                  PetPortrait(
                    photoUrl: (pet?['photoUrl'] ?? '').toString(),
                    size: 66,
                    background: lightGreen,
                    iconColor: green,
                    iconSize: 35,
                  ),

                  const SizedBox(height: 12),

                  Text(
                    widget.petName,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 5),

                  Text(
                    'Pet ID: ${widget.petId}',
                    style: PawLinkStyle.appDetail,
                  ),

                  const SizedBox(height: 23),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: PawLinkStyle.cardRadius,
                      border: Border.all(color: green, width: 1.5),
                    ),

                    child: updating
                        ? const CircularProgressIndicator(
                            semanticsLabel: 'Updating QR tag',
                          )
                        : revoked
                        ? const Text(
                            'This tag is revoked. Issue a new tag to enable public access.',
                            textAlign: TextAlign.center,
                          )
                        : _buildQr(snapshot, pet, publicId),
                  ),

                  const SizedBox(height: 16),

                  const Text(
                    'Scan to view pet information',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),

                  const SizedBox(height: 5),

                  const Text(
                    'This QR code identifies your pet without exposing private owner information.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: PawLinkStyle.secondaryText,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            OverflowBar(
              spacing: 12,
              overflowSpacing: 8,
              alignment: MainAxisAlignment.center,
              overflowAlignment: OverflowBarAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: canExportQr
                      ? () => _exportQr(publicId, share: true)
                      : null,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share QR'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: green,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    side: BorderSide(
                      color: canExportQr ? green : Colors.grey.shade400,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: canExportQr
                      ? () => _exportQr(publicId, share: false)
                      : null,
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download QR Code'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: canUseQr ? () => _previewPet(context, pet) : null,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Preview Public Pet Page'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: green,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  side: BorderSide(
                    color: canUseQr ? green : Colors.grey.shade400,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                ),
              ),
            ),

            if (publicId != null || revoked || recoverable) ...[
              const SizedBox(height: 12),
              Text(
                revoked
                    ? 'Tag status: Revoked'
                    : recoverable
                    ? 'Tag status: Invalid'
                    : 'Tag status: Active',
                style: PawLinkStyle.title,
              ),
              if (_changingTag)
                const LinearProgressIndicator(
                  semanticsLabel: 'Processing QR tag request',
                ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final action
                      in (revoked
                          ? [QrTagAction.issue]
                          : recoverable
                          ? [QrTagAction.recover]
                          : [QrTagAction.replace, QrTagAction.revoke]))
                    OutlinedButton(
                      onPressed: _changingTag || _isExporting || _isGenerating
                          ? null
                          : () => _changeTag(
                              action,
                              version,
                              pet?['lostMode'] == true,
                            ),
                      child: Text(action.label),
                    ),
                ],
              ),
            ],

            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: lightGreen,
                borderRadius: PawLinkStyle.cardRadius,
              ),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline, color: green, size: 22),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Privacy Protected: Emergency contact details are only disclosed when Lost Pet Mode is activated and verified.',
                      style: TextStyle(fontSize: 11, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQr(
    AsyncSnapshot<Map<String, dynamic>?> snapshot,
    Map<String, dynamic>? pet,
    String? publicId,
  ) {
    if (snapshot.hasError) {
      return const Text('Unable to load QR Code.');
    }
    if (!snapshot.hasData &&
        snapshot.connectionState == ConnectionState.waiting) {
      return const CircularProgressIndicator();
    }
    if (pet == null) {
      return const Text('Pet not found.');
    }
    if (!_isGenerating && publicId != null) {
      final qrPayload = publicPetLink(publicId);
      return LayoutBuilder(
        builder: (context, constraints) => QrImageView(
          key: ValueKey(qrPayload),
          data: qrPayload,
          version: QrVersions.auto,
          size: constraints.constrainWidth(230),
          backgroundColor: Colors.white,
          eyeStyle: const QrEyeStyle(
            eyeShape: QrEyeShape.square,
            color: PawLinkStyle.primaryText,
          ),
          dataModuleStyle: const QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: PawLinkStyle.primaryText,
          ),
        ),
      );
    }
    if (_isGenerating || _awaitingPublicId) {
      return const Column(
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 8),
          Text('Generating QR code...'),
        ],
      );
    }
    if (pet.containsKey('publicId')) {
      return const Text('The saved public QR ID is invalid.');
    }
    return Column(
      children: [
        ElevatedButton(
          onPressed: _generateQrCode,
          child: const Text('Generate QR code'),
        ),
        if (_generationError case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(message, textAlign: TextAlign.center),
          ),
      ],
    );
  }

  Future<void> _exportQr(String publicId, {required bool share}) async {
    if (_isGenerating ||
        _isExporting ||
        _changingTag ||
        _validPublicId(publicId) == null) {
      return;
    }
    if (share && kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Use Download QR Code to save the image.'),
        ),
      );
      return;
    }

    const fileName = 'pawlink-qr';
    final petStream = _petStream;
    setState(() => _isExporting = true);
    try {
      final png = await renderQrPng(publicPetLink(publicId));
      final db = FirebaseFirestore.instance;
      final [pet, tag] = await Future.wait([
        db
            .collection('pets')
            .doc(widget.petId)
            .get(const GetOptions(source: Source.server)),
        db
            .collection('publicPets')
            .doc(publicId)
            .get(const GetOptions(source: Source.server)),
      ]);
      if (!mounted || _petStream != petStream) return;
      if (pet.data()?['publicId'] != publicId ||
          !tag.exists ||
          pet.data()?['deletionStatus'] == 'deleting') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This QR tag is no longer active.')),
        );
        return;
      }

      if (share) {
        final renderBox = context.findRenderObject() as RenderBox?;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(png, mimeType: 'image/png')],
            fileNameOverrides: ['$fileName.png'],
            sharePositionOrigin: renderBox == null || !renderBox.hasSize
                ? null
                : renderBox.localToGlobal(Offset.zero) & renderBox.size,
          ),
        );
      } else if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: fileName,
          bytes: png,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      } else {
        await FileSaver.instance.saveAs(
          name: fileName,
          bytes: png,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      }
    } catch (_) {
      if (!mounted || _petStream != petStream) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            share
                ? 'Unable to share the QR image. Please try again.'
                : 'Unable to save the QR image. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _previewPet(BuildContext context, Map<String, dynamic>? pet) {
    if (_isGenerating ||
        pet == null ||
        _validPublicId(pet['publicId']) == null) {
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PublicPetScreen(
          petName: (pet['name'] ?? '').toString(),
          petId: widget.petId,
          species: (pet['species'] ?? '').toString(),
          breed: (pet['breed'] ?? '').toString(),
        ),
      ),
    );
  }
}
