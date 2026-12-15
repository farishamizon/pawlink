import '../theme/pawlink_style.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../firebase_environment.dart';
import 'pet_portrait.dart';

String _versionPhotoUrl(String url) {
  final uri = Uri.parse(url);
  return uri.replace(queryParameters: {
    ...uri.queryParameters,
    'v': DateTime.now().microsecondsSinceEpoch.toString(),
  }).toString();
}

class AddPetScreen extends StatefulWidget {
  final String? petId;

  const AddPetScreen({super.key, this.petId});

  bool get isEditMode => petId != null;
  @override
  State<AddPetScreen> createState() => _AddPetScreenState();
}

class _AddPetScreenState extends State<AddPetScreen> {
  static const pawGreen = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.mist;

  final _formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final breedController = TextEditingController();
  final dobController = TextEditingController();
  final weightController = TextEditingController();
  final microchipController = TextEditingController();
  final aboutController = TextEditingController();

  String? selectedSpecies;
  String? selectedGender;
  bool isSaving = false;

  DocumentReference<Map<String, dynamic>>? pendingPetRef;

  Uint8List? selectedPhotoBytes;
  String? existingPhotoUrl;
  final ImagePicker _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();

    if (widget.isEditMode) {
      loadPetData();
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    breedController.dispose();
    dobController.dispose();
    weightController.dispose();
    microchipController.dispose();
    aboutController.dispose();
    super.dispose();
  }

  Future<void> loadPetData() async {
    if (widget.petId == null) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('Please log in first.');
      }

      final doc = await FirebaseFirestore.instance
          .collection('pets')
          .doc(widget.petId)
          .get();

      if (!doc.exists) {
        throw Exception('Pet not found.');
      }

      final data = doc.data()!;

      if (data['ownerId'] != user.uid) {
        throw Exception('You are not allowed to edit this pet.');
      }

      if (!mounted) return;

      setState(() {
        nameController.text = (data['name'] ?? '').toString();
        existingPhotoUrl = petPhotoUrl((data['photoUrl'] ?? '').toString());
        breedController.text = (data['breed'] ?? '').toString();
        dobController.text = (data['dateOfBirth'] ?? '').toString();
        weightController.text = data['weightKg'] == null
            ? ''
            : data['weightKg'].toString();
        microchipController.text = (data['microchipId'] ?? '').toString();
        aboutController.text = (data['description'] ?? '').toString();

        selectedSpecies = data['species'] as String?;
        selectedGender = data['gender'] as String?;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to load pet: $e')));
    }
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime.now(),
    );

    if (picked != null) {
      setState(() {
        dobController.text =
            '${picked.day.toString().padLeft(2, '0')}/'
            '${picked.month.toString().padLeft(2, '0')}/'
            '${picked.year}';
      });
    }
  }

  Future<void> pickPetPhoto() async {
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1200,
      );

      if (photo == null) return;

      final bytes = await photo.readAsBytes();

      if (bytes.length > 5 * 1024 * 1024) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo must be smaller than 5 MB.')),
        );
        return;
      }

      if (!mounted) return;

      setState(() {
        selectedPhotoBytes = bytes;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to select photo: $e')));
    }
  }

  Future<void> savePet() async {
    if (!_formKey.currentState!.validate()) return;
    if (isSaving) return;

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please log in first.')));
      return;
    }

    final weightText = weightController.text.trim();
    final weight = weightText.isEmpty ? null : double.tryParse(weightText);

    if (weightText.isNotEmpty && (weight == null || weight <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid weight.')),
      );
      return;
    }

    setState(() => isSaving = true);

    try {
      // STEP 1: Create pet document only once.
      if (pendingPetRef == null) {
        final petRef = FirebaseFirestore.instance.collection('pets').doc();

        await petRef.set({
          'ownerId': user.uid,
          'name': nameController.text.trim(),
          'species': selectedSpecies,
          'breed': breedController.text.trim(),
          'gender': selectedGender,
          'dateOfBirth': dobController.text.trim(),
          'weightKg': weight,
          'microchipId': microchipController.text.trim(),
          'description': aboutController.text.trim(),
          'lostMode': false,
          'createdAt': FieldValue.serverTimestamp(),
        });

        pendingPetRef = petRef;
      }

      // STEP 2: Upload selected photo, if any.
      if (selectedPhotoBytes != null) {
        final storageRef = FirebaseStorage.instance
            .ref()
            .child('pet_photos')
            .child(pendingPetRef!.id)
            .child('profile.jpg');

        await storageRef.putData(
          selectedPhotoBytes!,
          SettableMetadata(contentType: 'image/jpeg'),
        );

        // STEP 3: Save photo URL in private pet profile.
        final photoUrl = _versionPhotoUrl(await storageRef.getDownloadURL());

        await pendingPetRef!.update({'photoUrl': photoUrl});
      }

      // STEP 4: Automatically create secure QR identity.
final functions = FirebaseFunctions.instanceFor(
  region: 'asia-southeast1',
);

final result = await functions
    .httpsCallable('ensurePetQRIdentity')
    .call({
      'petId': pendingPetRef!.id,
    });

if (result.data is! Map ||
    result.data['success'] != true) {
  throw Exception('Unable to prepare pet QR identity.');
}

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Pet added successfully!')));

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save pet or photo: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => isSaving = false);
      }
    }
  }


Future<void> updatePet() async {
  if (!_formKey.currentState!.validate()) return;
  if (isSaving || widget.petId == null) return;

  final user = FirebaseAuth.instance.currentUser;

  if (user == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Please log in first.')),
    );
    return;
  }

  final weightText = weightController.text.trim();
  final weight = weightText.isEmpty
      ? null
      : double.tryParse(weightText);

  if (weightText.isNotEmpty && (weight == null || weight <= 0)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Please enter a valid weight.')),
    );
    return;
  }

  setState(() => isSaving = true);

  try {
    final petRef = FirebaseFirestore.instance
        .collection('pets')
        .doc(widget.petId);

    // Verify ownership before updating.
    final petDoc = await petRef.get();

    if (!petDoc.exists || petDoc.data()?['ownerId'] != user.uid) {
      throw Exception('Pet not found or access denied.');
    }

    String? newPhotoUrl;

    // Upload a replacement photo only when selected.
    if (selectedPhotoBytes != null) {
      final storageRef = FirebaseStorage.instance
          .ref()
          .child('pet_photos')
          .child(widget.petId!)
          .child('profile.jpg');

      await storageRef.putData(
        selectedPhotoBytes!,
        SettableMetadata(contentType: 'image/jpeg'),
      );

      newPhotoUrl = _versionPhotoUrl(await storageRef.getDownloadURL());
    }

    // Update editable fields only.
    final updates = <String, dynamic>{
      'name': nameController.text.trim(),
      'species': selectedSpecies,
      'breed': breedController.text.trim(),
      'gender': selectedGender,
      'dateOfBirth': dobController.text.trim(),
      'weightKg': weight,
      'microchipId': microchipController.text.trim(),
      'description': aboutController.text.trim(),
    };

    if (newPhotoUrl != null) {
      updates['photoUrl'] = newPhotoUrl;
    }

    await petRef.update(updates);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pet profile updated successfully!')),
    );

    Navigator.pop(context, true);
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Failed to update pet: $e')),
    );
  } finally {
    if (mounted) {
      setState(() => isSaving = false);
    }
  }
}


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: pawGreen),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.isEditMode ? 'Edit Pet Profile' : 'Add New Pet',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: PawLinkScrollBody(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // PET PHOTO
                Center(
                  child: InkWell(
                    onTap: isSaving ? null : pickPetPhoto,
                    borderRadius: BorderRadius.circular(70),
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            Container(
                              width: 115,
                              height: 115,
                              decoration: const BoxDecoration(
                                color: lightGreen,
                                shape: BoxShape.circle,
                              ),
                              clipBehavior: Clip.antiAlias,

child: selectedPhotoBytes != null
    ? Image.memory(
        selectedPhotoBytes!,
        fit: BoxFit.cover,
      )
    : PetPortrait(
        photoUrl: existingPhotoUrl ?? '',
        size: 115,
        background: Colors.transparent,
        iconColor: pawGreen,
        iconSize: 52,
      ),

                            ),
                            Positioned(
                              right: 2,
                              bottom: 2,
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: pawGreen,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 3,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.camera_alt_outlined,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                         selectedPhotoBytes != null ||
        (existingPhotoUrl != null && existingPhotoUrl!.isNotEmpty)
    ? 'Change Pet Photo'
    : 'Add Pet Photo',
                          style: const TextStyle(
                            color: pawGreen,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                const _SectionTitle(icon: Icons.pets, title: 'Pet Information'),

                const SizedBox(height: 16),

                _label('Pet Name *'),
                _textField(
                  controller: nameController,
                  hint: 'e.g. Milo',
                  icon: Icons.pets_outlined,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter pet name';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 16),

                _label('Species *'),
                DropdownButtonFormField<String>(
                  initialValue: selectedSpecies,
                  decoration: _inputDecoration(
                    hint: 'Select species',
                    icon: Icons.category_outlined,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Dog', child: Text('Dog')),
                    DropdownMenuItem(value: 'Cat', child: Text('Cat')),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (value) {
                    setState(() {
                      selectedSpecies = value;
                    });
                  },
                  validator: (value) {
                    if (value == null) {
                      return 'Please select species';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 16),

                _label('Breed *'),
                _textField(
                  controller: breedController,
                  hint: 'e.g. Golden Retriever',
                  icon: Icons.category_outlined,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter breed';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 16),

                _label('Gender *'),
                DropdownButtonFormField<String>(
                  initialValue: selectedGender,
                  decoration: _inputDecoration(
                    hint: 'Select gender',
                    icon: Icons.wc_outlined,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Male', child: Text('Male')),
                    DropdownMenuItem(value: 'Female', child: Text('Female')),
                  ],
                  onChanged: (value) {
                    setState(() {
                      selectedGender = value;
                    });
                  },
                  validator: (value) {
                    if (value == null) {
                      return 'Please select gender';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 16),

                _label('Date of Birth'),
                TextFormField(
                  controller: dobController,
                  readOnly: true,
                  onTap: _selectDate,
                  decoration:
                      _inputDecoration(
                        hint: 'Select date of birth',
                        icon: Icons.calendar_month_outlined,
                      ).copyWith(
                        suffixIcon: const Icon(
                          Icons.calendar_today_outlined,
                          color: pawGreen,
                          size: 19,
                        ),
                      ),
                ),

                const SizedBox(height: 16),

                _label('Weight (kg)'),
                _textField(
                  controller: weightController,
                  hint: 'e.g. 24.5',
                  icon: Icons.monitor_weight_outlined,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),

                const SizedBox(height: 28),

                const _SectionTitle(
                  icon: Icons.badge_outlined,
                  title: 'Identification',
                ),

                const SizedBox(height: 16),

                _label('Microchip ID'),
                _textField(
                  controller: microchipController,
                  hint: 'Enter microchip number (optional)',
                  icon: Icons.memory_outlined,
                  keyboardType: TextInputType.number,
                ),

                const SizedBox(height: 8),

                Text(
                  'Leave this blank if your pet does not have a microchip.',
                  style: TextStyle(color: PawLinkStyle.secondaryText, fontSize: 12),
                ),

                const SizedBox(height: 28),

                const _SectionTitle(
                  icon: Icons.description_outlined,
                  title: 'About Your Pet',
                ),

                const SizedBox(height: 16),

                _label('Description'),
                TextFormField(
                  controller: aboutController,
                  maxLines: 4,
                  maxLength: 250,
                  decoration: _inputDecoration(
                    hint: 'Tell us about your pet\'s personality, habits, or important information...',
                    icon: Icons.edit_note_outlined,
                  ).copyWith(alignLabelWithHint: true),
                ),

                const SizedBox(height: 25),

                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton.icon(
                    onPressed: isSaving
    ? null
    : widget.isEditMode
        ? updatePet
        : savePet,
                    icon: const Icon(Icons.add, color: Colors.white),
                    label: Text(
                      isSaving
                          ? 'Saving...'
                          : widget.isEditMode
                          ? 'Save Changes'
                          : 'Add Pet',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: pawGreen,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: PawLinkStyle.cardRadius,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 7),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: PawLinkStyle.primaryText,
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      validator: validator,
      decoration: _inputDecoration(hint: hint, icon: icon),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
      prefixIcon: Icon(icon, color: pawGreen, size: 20),
      filled: true,
      fillColor: PawLinkStyle.ivory,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: PawLinkStyle.cardRadius,
        borderSide: BorderSide(color: PawLinkStyle.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: PawLinkStyle.cardRadius,
        borderSide: const BorderSide(color: pawGreen, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: PawLinkStyle.cardRadius,
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: PawLinkStyle.cardRadius,
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionTitle({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: PawLinkStyle.mist,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: PawLinkStyle.midnight),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: PawLinkStyle.primaryText,
          ),
        ),
      ],
    );
  }
}
