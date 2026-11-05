import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:geolocator/geolocator.dart';

class FoundPetReportScreen extends StatefulWidget {
  final String publicId;
  final String petName;

  const FoundPetReportScreen({
    super.key,
    required this.publicId,
    required this.petName,
  });

  @override
  State<FoundPetReportScreen> createState() =>
      _FoundPetReportScreenState();
}

class _FoundPetReportScreenState extends State<FoundPetReportScreen> {
  static const Color green = Color(0xFF0F9D58);

  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _locationController = TextEditingController();
  final _messageController = TextEditingController();

  final _functions =
      FirebaseFunctions.instanceFor(region: 'asia-southeast1');

  double? _latitude;
  double? _longitude;

  bool _isGettingLocation = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _useCurrentLocation() async {
    if (_isGettingLocation || _isSubmitting) return;

    setState(() => _isGettingLocation = true);

    try {
      final serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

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
    if (_isSubmitting || _isGettingLocation) return;

    if (!_formKey.currentState!.validate()) return;

    final location = _locationController.text.trim();

    if (location.isEmpty && _latitude == null) {
      _showMessage(
        'Please provide a location or use your current location.',
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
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

    if (confirmed != true || !mounted) return;

    setState(() => _isSubmitting = true);

    try {
      final callable =
          _functions.httpsCallable('submitFoundPetReport');

      final result = await callable.call<Map<String, dynamic>>({
        'publicId': widget.publicId,
        'finderName': _nameController.text.trim(),
        'finderPhone': _phoneController.text.trim(),
        'locationDescription': location,
        'latitude': _latitude,
        'longitude': _longitude,
        'message': _messageController.text.trim(),
      });

      if (result.data['success'] != true) {
        throw Exception('Report submission failed.');
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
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
      _showMessage(
        error.message ?? 'Unable to submit report.',
      );
    } catch (error) {
      _showMessage(
        'Something went wrong. Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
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
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('I Found This Pet'),
        backgroundColor: Colors.white,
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
                        const Center(
                          child: Icon(
                            Icons.pets,
                            size: 55,
                            color: green,
                          ),
                        ),

                        const SizedBox(height: 15),

                        Center(
                          child: Text(
                            'Found ${widget.petName}?',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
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

                        if (_latitude != null &&
                            _longitude != null) ...[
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

                        const SizedBox(height: 12),

                        const Text(
                          'Your submitted details will be shared '
                          'with the pet owner only. '
                          'Location access is optional.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),

                        const SizedBox(height: 22),

                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed:
                                _isSubmitting ? null : _submitReport,
                            icon: const Icon(Icons.send),
                            label: Text(
                              _isSubmitting
                                  ? 'Submitting Report...'
                                  : 'Submit Found Pet Report',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: green,
                              foregroundColor: Colors.white,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 16),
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