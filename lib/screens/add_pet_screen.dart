import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AddPetScreen extends StatefulWidget {
  const AddPetScreen({super.key});

  @override
  State<AddPetScreen> createState() => _AddPetScreenState();
}

class _AddPetScreenState extends State<AddPetScreen> {
  static const pawGreen = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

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


Future<void> savePet() async {
  if (!_formKey.currentState!.validate()) return;
  if (isSaving) return;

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
    await FirebaseFirestore.instance.collection('pets').add({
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

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pet added successfully!'),
      ),
    );

    Navigator.pop(context, true);
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Failed to save pet: $e')),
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: pawGreen,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Add New Pet',
          style: TextStyle(
            color: Color(0xFF222222),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // PET PHOTO
                Center(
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
                            child: const Icon(
                              Icons.pets,
                              size: 52,
                              color: pawGreen,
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
                      const Text(
                        'Add Pet Photo',
                        style: TextStyle(
                          color: pawGreen,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                const _SectionTitle(
                  icon: Icons.pets,
                  title: 'Pet Information',
                ),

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
                    DropdownMenuItem(
                      value: 'Dog',
                      child: Text('Dog'),
                    ),
                    DropdownMenuItem(
                      value: 'Cat',
                      child: Text('Cat'),
                    ),
                    DropdownMenuItem(
                      value: 'Other',
                      child: Text('Other'),
                    ),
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
                    DropdownMenuItem(
                      value: 'Male',
                      child: Text('Male'),
                    ),
                    DropdownMenuItem(
                      value: 'Female',
                      child: Text('Female'),
                    ),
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
                  decoration: _inputDecoration(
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
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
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
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                  ),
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
                    hint:
                        'Tell us about your pet\'s personality, habits, or important information...',
                    icon: Icons.edit_note_outlined,
                  ).copyWith(
                    alignLabelWithHint: true,
                  ),
                ),

                const SizedBox(height: 25),

                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton.icon(
                    onPressed: isSaving ? null : savePet,
                    icon: const Icon(
                      Icons.add,
                      color: Colors.white,
                    ),
                    label: Text(
  isSaving ? 'Saving...' : 'Add Pet',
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
                        borderRadius: BorderRadius.circular(15),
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
      padding: const EdgeInsets.only(
        left: 2,
        bottom: 7,
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF333333),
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
      decoration: _inputDecoration(
        hint: hint,
        icon: icon,
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: Colors.grey.shade400,
        fontSize: 13,
      ),
      prefixIcon: Icon(
        icon,
        color: pawGreen,
        size: 20,
      ),
      filled: true,
      fillColor: const Color(0xFFFAFAFA),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Colors.grey.shade200,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: pawGreen,
          width: 1.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: Colors.redAccent,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: Colors.redAccent,
          width: 1.5,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionTitle({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFFF0FAF4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 18,
            color: const Color(0xFF0F9D58),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Color(0xFF222222),
          ),
        ),
      ],
    );
  }
}