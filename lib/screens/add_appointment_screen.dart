
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AddAppointmentScreen extends StatefulWidget {
  final String petId;

  const AddAppointmentScreen({
    super.key,
    required this.petId,
  });

  @override
  State<AddAppointmentScreen> createState() =>
      _AddAppointmentScreenState();
}

class _AddAppointmentScreenState
    extends State<AddAppointmentScreen> {
  static const green = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

  final _formKey = GlobalKey<FormState>();

  final clinicController = TextEditingController();
  final notesController = TextEditingController();

  String appointmentType = 'Check-up';
  DateTime? appointmentDate;
  TimeOfDay? appointmentTime;
  bool isSaving = false;

  final List<String> appointmentTypes = [
    'Check-up',
    'Vaccination',
    'Grooming',
    'Surgery',
    'Dental Care',
    'Other',
  ];

  @override
  void dispose() {
    clinicController.dispose();
    notesController.dispose();
    super.dispose();
  }

  Future<void> selectDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: appointmentDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );

    if (picked != null && mounted) {
      setState(() {
        appointmentDate = picked;
      });
    }
  }

  Future<void> selectTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: appointmentTime ?? TimeOfDay.now(),
    );

    if (picked != null && mounted) {
      setState(() {
        appointmentTime = picked;
      });
    }
  }

  Widget buildSectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Color(0xFF333333),
        ),
      ),
    );
  }

  Widget buildTextField({
    required String label,
    required TextEditingController controller,
    String? hint,
    bool optional = false,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSectionLabel(label),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.all(15),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Colors.grey.shade300,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Colors.grey.shade300,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: green,
                width: 1.5,
              ),
            ),
          ),
          validator: optional
              ? null
              : (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'This field is required.';
                  }
                  return null;
                },
        ),
      ],
    );
  }

  Widget buildPickerField({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSectionLabel(label),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 15,
              vertical: 17,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.grey.shade300,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: green, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      color: value.startsWith('Select')
                          ? Colors.grey
                          : const Color(0xFF333333),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down,
                  color: Colors.grey,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  
Future<void> saveAppointment() async {
  if (isSaving) return;

  if (!_formKey.currentState!.validate()) return;

  if (appointmentDate == null || appointmentTime == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Please select an appointment date and time.',
        ),
      ),
    );
    return;
  }

  final selectedDateTime = DateTime(
    appointmentDate!.year,
    appointmentDate!.month,
    appointmentDate!.day,
    appointmentTime!.hour,
    appointmentTime!.minute,
  );

  if (!selectedDateTime.isAfter(DateTime.now())) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Appointment date and time must be in the future.',
        ),
      ),
    );
    return;
  }

  final user = FirebaseAuth.instance.currentUser;

  if (user == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Please log in again.'),
      ),
    );
    return;
  }

  setState(() {
    isSaving = true;
  });

  try {
    await FirebaseFirestore.instance
        .collection('pets')
        .doc(widget.petId)
        .collection('appointments')
        .add({
      'appointmentType': appointmentType,
      'appointmentDate': Timestamp.fromDate(selectedDateTime),
      'clinic': clinicController.text.trim(),
      'notes': notesController.text.trim(),
      'status': 'Scheduled',
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Appointment added successfully!'),
      ),
    );

    Navigator.pop(context, true);
  } on FirebaseException catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to save appointment: ${e.message ?? e.code}',
        ),
      ),
    );
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Failed to save appointment: $e'),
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


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Add Appointment',
          style: TextStyle(
            color: Color(0xFF222222),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      color: green,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Schedule a veterinary appointment for your pet.',
                        style: TextStyle(
                          color: green,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 25),

              buildSectionLabel('Appointment Type'),

              DropdownButtonFormField<String>(
                initialValue: appointmentType,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.all(15),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                items: appointmentTypes.map((type) {
                  return DropdownMenuItem(
                    value: type,
                    child: Text(type),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      appointmentType = value;
                    });
                  }
                },
              ),

              const SizedBox(height: 20),

              buildPickerField(
                label: 'Appointment Date',
                value: appointmentDate == null
                    ? 'Select appointment date'
                    : formatDate(appointmentDate!),
                icon: Icons.calendar_today_outlined,
                onTap: selectDate,
              ),

              const SizedBox(height: 20),

              buildPickerField(
                label: 'Appointment Time',
                value: appointmentTime == null
                    ? 'Select appointment time'
                    : appointmentTime!.format(context),
                icon: Icons.access_time,
                onTap: selectTime,
              ),

              const SizedBox(height: 20),

              buildTextField(
                label: 'Veterinary Clinic',
                controller: clinicController,
                hint: 'Enter veterinary clinic name',
              ),

              const SizedBox(height: 20),

              buildTextField(
                label: 'Notes (Optional)',
                controller: notesController,
                hint: 'Additional appointment details',
                optional: true,
                maxLines: 4,
              ),

              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: isSaving ? null : saveAppointment,
                  icon: const Icon(Icons.check),
                  label: Text(
  isSaving ? 'Saving...' : 'Save Appointment',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
