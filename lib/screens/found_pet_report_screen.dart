import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../firebase_environment.dart';
import '../services/finder_photo_compression_stub.dart'
    if (dart.library.js_interop) '../services/finder_photo_compression_web.dart';
import '../services/finder_photo_limits.dart';
import '../services/found_pet_photo_draft.dart';
import '../theme/pawlink_style.dart';
import 'pet_portrait.dart';
import 'found_pet_video_player.dart';

class FoundPetReportScreen extends StatefulWidget {
  final String publicId;
  final String petName;
  final String petPhotoUrl;

  const FoundPetReportScreen({
    super.key,
    required this.publicId,
    required this.petName,
    this.petPhotoUrl = '',
  });

  @override
  State<FoundPetReportScreen> createState() => _FoundPetReportScreenState();
}

class _FoundPetReportScreenState extends State<FoundPetReportScreen> {
  static const Color green = PawLinkStyle.midnight;

  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _locationController = TextEditingController();
  final _messageController = TextEditingController();

  final _functions = FirebaseFunctions.instanceFor(region: 'asia-southeast1');

  double? _latitude;
  double? _longitude;

  bool _isGettingLocation = false;
  bool _isSubmitting = false;
  bool _confirmingSubmission = false;
  bool _picking = false;
  String? _photoProgress;
  final _photos = <Uint8List>[];
  Uint8List? _video;
  String _videoMime = 'video/mp4';
  bool _videoEnabled = false;
  late final _draft = FoundPetPhotoDraft(_functions);

  @override
  void initState() {
    super.initState();
    _videoEnabled = useCloudMedia;
    if (useFirebaseEmulators && kIsWeb) unawaited(_checkVideo());
  }

  Future<void> _checkVideo() async {
    try {
      final result = await _functions
          .httpsCallable('foundPetVideoAvailability')
          .call<Map<String, dynamic>>();
      if (mounted) {
        setState(() => _videoEnabled = result.data['enabled'] == true);
      }
    } on FirebaseFunctionsException {
      // Photos and text remain available while the local video worker is offline.
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    setState(() => _picking = true);
    try {
      final file = await ImagePicker().pickVideo(
        source: source,
        maxDuration: const Duration(seconds: 30),
      );
      if (file == null || !mounted) return;
      final size = await file.length();
      if (size < 1 || size > FoundPetPhotoDraft.maxVideoBytes) {
        _showMessage('Choose a video no larger than 20 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty ||
          bytes.length > FoundPetPhotoDraft.maxVideoBytes ||
          _photos.fold(bytes.length, (total, photo) => total + photo.length) >
              FoundPetPhotoDraft.maxCombinedBytes) {
        _showMessage('Video is limited to 20 MB and all attachments to 35 MB.');
        return;
      }
      unawaited(_draft.cancel());
      setState(() {
        _video = bytes;
        _videoMime = file.mimeType?.startsWith('video/') == true
            ? file.mimeType!
            : file.name.toLowerCase().endsWith('.webm')
            ? 'video/webm'
            : 'video/mp4';
      });
    } catch (_) {
      _showMessage(
        'Could not select video. Try choosing a recording from your gallery.',
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _videoPicker() {
    final canPick = !_isSubmitting && !_picking;
    final clip = _video;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Video (optional)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'One video, up to 30 seconds and 20 MB. Total attachments up to 35 MB.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: canPick ? () => _pickVideo(ImageSource.camera) : null,
              icon: const Icon(Icons.videocam_outlined),
              label: const Text('Record video'),
            ),
            OutlinedButton.icon(
              onPressed: canPick ? () => _pickVideo(ImageSource.gallery) : null,
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Choose video'),
            ),
          ],
        ),
        if (clip != null) ...[
          const SizedBox(height: 8),
          if (kIsWeb && (_confirmingSubmission || _isSubmitting))
            const AspectRatio(
              aspectRatio: 16 / 9,
              child: Center(child: Text('Video preview paused')),
            )
          else
            FoundPetVideoPlayer(
              key: ObjectKey(clip),
              bytes: clip,
              mime: _videoMime,
            ),
          TextButton.icon(
            onPressed: canPick
                ? () {
                    unawaited(_draft.cancel());
                    setState(() => _video = null);
                  }
                : null,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Remove video'),
          ),
        ],
      ],
    );
  }

  Future<void> _pickPhotos(ImageSource source) async {
    setState(() => _picking = true);
    try {
      final picker = ImagePicker();
      final remaining = FoundPetPhotoDraft.maxPhotos - _photos.length;
      final List<XFile> selected;
      if (source == ImageSource.camera || remaining == 1) {
        final image = await picker.pickImage(source: source);
        selected = [?image];
      } else {
        selected = await picker.pickMultiImage(limit: remaining);
      }
      final accepted = <Uint8List>[];
      var rejected = 0;
      for (final photo in selected.take(remaining)) {
        try {
          final limit = kIsWeb ? finderPhotoInputLimit : FoundPetPhotoDraft.maxBytes;
          final length = await photo.length();
          if (length == 0 || length > limit) throw const FormatException();
          final original = await photo.readAsBytes();
          if (original.length != length) throw const FormatException();
          final bytes = await prepareFinderPhoto(original);
          if (bytes.isEmpty || bytes.length >= FoundPetPhotoDraft.maxBytes) {
            throw const FormatException();
          }
          accepted.add(bytes);
        } catch (_) {
          rejected++;
        }
        if (!mounted) return;
      }
      if (rejected > 0) {
        _showMessage('Some photos could not be prepared. Try a smaller JPEG, PNG or WebP.');
      }
      if (!mounted || accepted.isEmpty) return;
      unawaited(_draft.cancel());
      setState(() => _photos.addAll(accepted));
    } catch (_) {
      _showMessage(
        'Could not open the photo picker. Try selecting from your gallery.',
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _photoPicker() {
    final canPick =
        !_isSubmitting &&
        !_picking &&
        _photos.length < FoundPetPhotoDraft.maxPhotos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Photos (optional) · ${_photos.length}/${FoundPetPhotoDraft.maxPhotos}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'Up to 3 JPEG, PNG or WebP photos, 5 MB each. The pet owner can view them.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: canPick ? () => _pickPhotos(ImageSource.camera) : null,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
            OutlinedButton.icon(
              onPressed: canPick
                  ? () => _pickPhotos(ImageSource.gallery)
                  : null,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Choose photos'),
            ),
          ],
        ),
        if (_photos.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var index = 0; index < _photos.length; index++)
                SizedBox(
                  key: ObjectKey(_photos[index]),
                  width: 100,
                  height: 100,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: PawLinkStyle.cardRadius,
                        child: Image.memory(
                          _photos[index],
                          fit: BoxFit.cover,
                          cacheWidth: kIsWeb ? null : 240,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IconButton.filled(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 30,
                            height: 30,
                          ),
                          style: const ButtonStyle(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          tooltip: 'Remove photo ${index + 1}',
                          onPressed: _isSubmitting || _picking
                              ? null
                              : () {
                                  unawaited(_draft.cancel());
                                  setState(() => _photos.removeAt(index));
                                },
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (_photoProgress != null) ...[
          const SizedBox(height: 12),
          Text(_photoProgress!),
          const LinearProgressIndicator(),
        ],
      ],
    );
  }

  @override
  void dispose() {
    if (_photos.isNotEmpty || _video != null) unawaited(_draft.cancel());
    _nameController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _useCurrentLocation() async {
    if (_isGettingLocation || _isSubmitting) return;

    setState(() => _isGettingLocation = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        _showMessage(
          'Location services are disabled. '
          'Please enter the location manually.',
        );
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showMessage(
          'Location permission was not granted. '
          'You can enter the location manually.',
        );
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );

      if (!mounted) return;

      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });

      _showMessage('Current location captured successfully!');
    } catch (error) {
      _showMessage(
        'Unable to get your location. '
        'Please enter the location manually.',
      );
    } finally {
      if (mounted) {
        setState(() => _isGettingLocation = false);
      }
    }
  }

  Future<void> _submitReport() async {
    if (_isSubmitting || _confirmingSubmission || _isGettingLocation || _picking) return;

    if (!_formKey.currentState!.validate()) return;

    final location = _locationController.text.trim();

    if (location.isEmpty && _latitude == null) {
      _showMessage('Please provide a location or use your current location.');
      return;
    }

    setState(() => _confirmingSubmission = true);
    if (kIsWeb && _video != null) {
      // Detach the native video surface before Flutter opens the modal.
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Submit Found Pet Report?'),
        content: Text(
          'Your report about ${widget.petName} will be '
          'shared with the pet owner.\n\n'
          'If you included your location or contact details, '
          'the owner will be able to view them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    setState(() {
      _confirmingSubmission = false;
      _isSubmitting = confirmed == true;
    });
    if (confirmed != true) return;

    try {
      final report = <String, dynamic>{
        'publicId': widget.publicId,
        'finderName': _nameController.text.trim(),
        'finderPhone': _phoneController.text.trim(),
        'locationDescription': location,
        'latitude': _latitude,
        'longitude': _longitude,
        'message': _messageController.text.trim(),
      };
      final bool success;
      if (foundPetMediaAvailable && (_photos.isNotEmpty || _video != null)) {
        success = await _draft.submit(report, _photos, (progress) {
          if (mounted) setState(() => _photoProgress = progress);
        }, video: _video);
      } else {
        final result = await _functions
            .httpsCallable('submitFoundPetReport')
            .call<Map<String, dynamic>>(report);
        success = result.data['success'] == true;
      }

      if (!success) {
        throw Exception('Report submission failed.');
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('Report Submitted!'),
          content: Text(
            'Thank you for helping ${widget.petName}!\n\n'
            'Your report has been sent to the pet owner.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } on FirebaseFunctionsException catch (error) {
      if ((_photos.isNotEmpty || _video != null) &&
          error.code == 'failed-precondition') {
        unawaited(_draft.cancel());
      }
      _showMessage(error.message ?? 'Unable to submit report.');
    } catch (error) {
      _showMessage('Something went wrong. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _photoProgress = null;
        });
      }
    }
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    int? maxLength,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      enabled: !_isSubmitting,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: PawLinkStyle.cardRadius),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        title: const Text('I Found This Pet'),
        backgroundColor: PawLinkStyle.coral,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: PetPortrait(
                            photoUrl: widget.petPhotoUrl,
                            size: 70,
                            background: PawLinkStyle.coral,
                            iconColor: PawLinkStyle.warning,
                            iconSize: 34,
                          ),
                        ),

                        const SizedBox(height: 15),

                        Center(
                          child: Text(
                            'Found ${widget.petName}?',
                            textAlign: TextAlign.center,
                            style: PawLinkStyle.appHeadline,
                          ),
                        ),

                        const SizedBox(height: 10),

                        const Text(
                          'Help reunite this pet with its owner '
                          'by submitting a found pet report.',
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 28),

                        _buildTextField(
                          controller: _nameController,
                          label: 'Your Name (Optional)',
                          maxLength: 80,
                        ),

                        const SizedBox(height: 12),

                        _buildTextField(
                          controller: _phoneController,
                          label: 'Contact Number (Optional)',
                          keyboardType: TextInputType.phone,
                          maxLength: 30,
                        ),

                        const SizedBox(height: 22),

                        const Text(
                          'Location Where Pet Was Found',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 12),

                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _isGettingLocation || _isSubmitting
                                ? null
                                : _useCurrentLocation,
                            icon: _isGettingLocation
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.my_location),
                            label: Text(
                              _isGettingLocation
                                  ? 'Getting Location...'
                                  : 'Use My Current Location',
                            ),
                          ),
                        ),

                        if (_latitude != null && _longitude != null) ...[
                          const SizedBox(height: 10),

                          const Text(
                            'GPS location captured.',
                            style: TextStyle(
                              color: green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          TextButton.icon(
                            onPressed: _isSubmitting
                                ? null
                                : () {
                                    setState(() {
                                      _latitude = null;
                                      _longitude = null;
                                    });
                                  },
                            icon: const Icon(Icons.close),
                            label: const Text('Remove GPS Location'),
                          ),
                        ],

                        const SizedBox(height: 15),

                        _buildTextField(
                          controller: _locationController,
                          label: 'Location Description',
                          hint: 'e.g. Near the playground, Taman Mawar',
                          maxLines: 2,
                          maxLength: 300,
                        ),

                        const SizedBox(height: 12),

                        _buildTextField(
                          controller: _messageController,
                          label: 'Additional Message (Optional)',
                          maxLines: 3,
                          maxLength: 1000,
                        ),

                        if (foundPetMediaAvailable) ...[
                          const SizedBox(height: 18),
                          _photoPicker(),
                        ],
                        if (_videoEnabled) ...[
                          const SizedBox(height: 20),
                          _videoPicker(),
                        ],

                        const SizedBox(height: 12),

                        const Text(
                          'Your submitted details will be shared '
                          'with the pet owner only. '
                          'Location access is optional.',
                          style: TextStyle(
                            fontSize: 12,
                            color: PawLinkStyle.secondaryText,
                          ),
                        ),

                        const SizedBox(height: 22),

                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _isSubmitting || _picking
                                ? null
                                : _submitReport,
                            icon: const Icon(Icons.send),
                            label: Text(
                              _isSubmitting
                                  ? 'Submitting Report...'
                                  : 'Submit Found Pet Report',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: green,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
