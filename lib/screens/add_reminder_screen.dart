
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'add_vaccination_screen.dart';
import 'add_appointment_screen.dart';

class AddReminderScreen extends StatefulWidget {
  const AddReminderScreen({super.key});

  @override
  State<AddReminderScreen> createState() => _AddReminderScreenState();
}

class _AddReminderScreenState extends State<AddReminderScreen> {
  static const Color green = Color(0xFF0F9D58);
  static const Color lightGreen = Color(0xFFF0FAF4);

  final _formKey = GlobalKey<FormState>();

  final titleController = TextEditingController();
  final notesController = TextEditingController();

  String? selectedPetId;
  String? selectedPetName;
  String? selectedType;

  DateTime? selectedDate;
  TimeOfDay? selectedTime;

  bool isSaving = false;
  bool isOpeningHealthForm = false;

  final List<String> reminderTypes = [
    'Vaccination',
    'Vet Appointment',
    'Medication',
    'Grooming',
    'Other',
  ];

  @override
  void dispose() {
    titleController.dispose();
    notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );

    if (picked != null && mounted) {
      setState(() {
        selectedDate = picked;
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: selectedTime ?? TimeOfDay.now(),
    );

    if (picked != null && mounted) {
      setState(() {
        selectedTime = picked;
      });
    }
  }

  String get formattedDate {
    if (selectedDate == null) {
      return 'Select reminder date';
    }

    final date = selectedDate!;

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  // =========================================================
  // OPEN HEALTH RECORD FORM
  // =========================================================

  Future<void> _openHealthRecordForm(String type) async {
    if (isOpeningHealthForm || isSaving) return;

    if (selectedPetId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a pet first.'),
        ),
      );

      setState(() {
        selectedType = null;
      });

      return;
    }

    Widget screen;

    if (type == 'Vaccination') {
      screen = AddVaccinationScreen(
        petId: selectedPetId!,
      );
    } else if (type == 'Vet Appointment') {
      screen = AddAppointmentScreen(
        petId: selectedPetId!,
      );
    } else {
      return;
    }

    setState(() {
      isOpeningHealthForm = true;
    });

    try {
      final result = await Navigator.push<dynamic>(
        context,
        MaterialPageRoute(
          builder: (context) => screen,
        ),
      );

      if (!mounted) return;

      if (result == true) {
        // Record saved successfully.
        // Close Add Reminder and return to Reminders List.
        Navigator.pop(context, true);
        return;
      }

      // User cancelled or the form returned without a result.
      // Reset the category to avoid reopening the form.
      setState(() {
        selectedType = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          isOpeningHealthForm = false;
        });
      }
    }
  }

  // =========================================================
  // SAVE MANUAL REMINDER
  // =========================================================

  Future<void> _saveReminder() async {
    if (isSaving || isOpeningHealthForm) return;

    // Vaccination and Vet Appointment must use
    // their dedicated Health Records forms.
    if (selectedType == 'Vaccination' ||
        selectedType == 'Vet Appointment') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please complete the vaccination or appointment form.',
          ),
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (selectedPetId == null || selectedPetName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a pet.'),
        ),
      );
      return;
    }

    if (selectedDate == null || selectedTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a date and time.'),
        ),
      );
      return;
    }

    final reminderDateTime = DateTime(
      selectedDate!.year,
      selectedDate!.month,
      selectedDate!.day,
      selectedTime!.hour,
      selectedTime!.minute,
    );

    if (!reminderDateTime.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a future date and time.'),
        ),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please log in to save reminders.'),
        ),
      );
      return;
    }

    setState(() {
      isSaving = true;
    });

    try {
      await FirebaseFirestore.instance.collection('reminders').add({
        'ownerId': user.uid,
        'petId': selectedPetId!,
        'petName': selectedPetName!,
        'title': titleController.text.trim(),
        'type': selectedType!,
        'reminderDateTime': Timestamp.fromDate(reminderDateTime),
        'notes': notesController.text.trim(),
        'status': 'upcoming',
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reminder saved successfully!'),
          backgroundColor: green,
        ),
      );

      Navigator.pop(context, true);
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to save reminder: ${e.message ?? e.code}',
          ),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isSaving = false;
        });
      }
    }
  }

  // =========================================================
  // INPUT DECORATION
  // =========================================================

  InputDecoration _decoration(String hint, IconData icon) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: Colors.grey,
        fontSize: 13,
      ),
      prefixIcon: Icon(icon, color: green),
      filled: true,
      fillColor: const Color(0xFFFAFAFA),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: green,
          width: 1.5,
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // =========================================================
  // PET DROPDOWN
  // =========================================================

  Widget _petDropdown() {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Text(
        'Please log in to select a pet.',
        style: TextStyle(color: Colors.red),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('pets')
          .where('ownerId', isEqualTo: user.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Unable to load pets. Please try again.',
            style: TextStyle(color: Colors.red),
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: green),
          );
        }

        final pets = snapshot.data!.docs;

        if (pets.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: lightGreen,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: green),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No pets found. Please register a pet first.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          );
        }

        final validSelectedPetId =
            pets.any((pet) => pet.id == selectedPetId)
                ? selectedPetId
                : null;

        return DropdownButtonFormField<String>(
          key: ValueKey(validSelectedPetId),
          initialValue: validSelectedPetId,
          decoration: _decoration(
            'Choose your pet',
            Icons.pets,
          ),
          items: pets.map((pet) {
            final data = pet.data();
            final name =
                (data['name'] ?? 'Unnamed Pet').toString();

            return DropdownMenuItem<String>(
              value: pet.id,
              child: Text(name),
            );
          }).toList(),
          onChanged: (isSaving || isOpeningHealthForm)
              ? null
              : (value) {
                  if (value == null) return;

                  final selectedPet = pets.firstWhere(
                    (pet) => pet.id == value,
                  );

                  setState(() {
                    selectedPetId = selectedPet.id;
                    selectedPetName =
                        (selectedPet.data()['name'] ??
                                'Unnamed Pet')
                            .toString();
                  });
                },
          validator: (value) {
            if (value == null) {
              return 'Please select a pet';
            }
            return null;
          },
        );
      },
    );
  }

  // =========================================================
  // UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: (isSaving || isOpeningHealthForm)
              ? null
              : () => Navigator.pop(context),
        ),
        title: const Text(
          'Add Reminder',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: lightGreen,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: green,
                        size: 35,
                      ),
                      SizedBox(width: 15),
                      Expanded(
                        child: Text(
                          'Schedule important care for your furry friend!',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                // SELECT PET
                _label('Select Pet *'),
                _petDropdown(),

                const SizedBox(height: 20),

                // REMINDER TYPE
                _label('Reminder Type *'),
                DropdownButtonFormField<String>(
                  key: ValueKey(selectedType),
                  initialValue: selectedType,
                  decoration: _decoration(
                    'Choose reminder type',
                    Icons.category_outlined,
                  ),
                  items: reminderTypes.map((type) {
                    return DropdownMenuItem<String>(
                      value: type,
                      child: Text(type),
                    );
                  }).toList(),
                  onChanged: (isSaving || isOpeningHealthForm)
                      ? null
                      : (value) async {
                          if (value == null) return;

                          setState(() {
                            selectedType = value;
                          });

                          if (value == 'Vaccination' ||
                              value == 'Vet Appointment') {
                            await _openHealthRecordForm(value);
                          }
                        },
                  validator: (value) {
                    if (value == null) {
                      return 'Please select reminder type';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 20),

                // REMINDER TITLE
                _label('Reminder Title *'),
                TextFormField(
                  controller: titleController,
                  enabled: !isSaving && !isOpeningHealthForm,
                  decoration: _decoration(
                    'e.g. Give medication',
                    Icons.edit_note_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter reminder title';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 20),

                // REMINDER DATE
                _label('Reminder Date *'),
                InkWell(
                  onTap: (isSaving || isOpeningHealthForm)
                      ? null
                      : _pickDate,
                  child: InputDecorator(
                    decoration: _decoration(
                      'Select reminder date',
                      Icons.calendar_month_outlined,
                    ),
                    child: Text(
                      formattedDate,
                      style: TextStyle(
                        fontSize: 14,
                        color: selectedDate == null
                            ? Colors.grey
                            : Colors.black87,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // REMINDER TIME
                _label('Reminder Time *'),
                InkWell(
                  onTap: (isSaving || isOpeningHealthForm)
                      ? null
                      : _pickTime,
                  child: InputDecorator(
                    decoration: _decoration(
                      'Select reminder time',
                      Icons.access_time,
                    ),
                    child: Text(
                      selectedTime == null
                          ? 'Select reminder time'
                          : selectedTime!.format(context),
                      style: TextStyle(
                        fontSize: 14,
                        color: selectedTime == null
                            ? Colors.grey
                            : Colors.black87,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // ADDITIONAL NOTES
                _label('Additional Notes'),
                TextFormField(
                  controller: notesController,
                  enabled: !isSaving && !isOpeningHealthForm,
                  maxLines: 4,
                  maxLength: 250,
                  decoration: _decoration(
                    'Add any important details (optional)',
                    Icons.description_outlined,
                  ),
                ),

                const SizedBox(height: 30),

                // SAVE BUTTON
                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton.icon(
                    onPressed: (isSaving || isOpeningHealthForm)
                        ? null
                        : _saveReminder,
                    icon: isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(
                            Icons.check,
                            color: Colors.white,
                          ),
                    label: Text(
                      isSaving ? 'Saving...' : 'Save Reminder',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: green,
                      disabledBackgroundColor: green,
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
}
